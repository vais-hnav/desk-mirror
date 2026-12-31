package io.github.vaishnav.deskmirror;

import android.net.Network;
import android.net.ssl.SSLSockets;
import java.io.*;
import java.net.*;
import java.security.*;
import java.util.Arrays;
import java.util.concurrent.*;
import javax.net.ssl.SSLSocket;

/** One socket per attempt. Dispatch to the service on its main executor, with
 * bounded queues in both directions. An overloaded link must end the share. */
final class PhoneLink {
    interface Events {
        void compare(PhoneLink link, String code);
        void online(PhoneLink link, PairStore.Peer newPair);
        void command(PhoneLink link, Wire.Packet packet);
        void ended(PhoneLink link, int reason);
    }

    private static final int BUFFER_BUDGET = 6 * 1024 * 1024;
    private final ArrayBlockingQueue<Wire.Packet> outbound = new ArrayBlockingQueue<>(64);
    private final Semaphore space = new Semaphore(BUFFER_BUDGET);
    private final Semaphore inbound = new Semaphore(64);
    private final Events events;
    private final Executor main;
    private final Network network;
    final Endpoint endpoint;
    private final PairStore.Peer saved;
    private volatile Socket raw;
    private volatile Thread writer;
    private volatile boolean closing;
    private volatile boolean approved;

    PhoneLink(Discovery.Candidate candidate, PairStore.Peer saved, Executor main, Events events) {
        this.endpoint = candidate.endpoint();
        this.network = candidate.network();
        this.saved = saved;
        this.main = main;
        this.events = events;
    }

    void start() { new Thread(this::run, "DeskMirror reader").start(); }

    void confirm() {
        if (approved) return;
        approved = true;
        send(new Wire.Packet(Wire.CONFIRM));
    }

    synchronized boolean send(Wire.Packet packet) {
        if (closing) return false;
        if (space.tryAcquire(packet.body().length) && outbound.offer(packet)) return true;
        abort();
        return false;
    }

    /** Do not block a UI thread on TLS shutdown, even on a failed Wi-Fi link. */
    synchronized void close(int reason) {
        if (closing) return;
        closing = true;
        outbound.clear();
        outbound.offer(new Wire.Packet(reason));
        CompletableFuture.delayedExecutor(500, TimeUnit.MILLISECONDS).execute(this::abort);
    }

    private void abort() {
        closing = true;
        Thread thread = writer;
        if (thread != null && thread != Thread.currentThread()) thread.interrupt();
        Socket socket = raw;
        if (socket != null) {
            try { socket.close(); } catch (IOException ignored) { }
        }
    }

    private void writeLoop(DataOutputStream out) {
        try {
            while (true) {
                Wire.Packet packet = outbound.take();
                packet.write(out);
                out.flush();
                space.release(packet.body().length);
                if (packet.kind() == Wire.CLOSE || packet.kind() == Wire.FORGET) return;
            }
        } catch (InterruptedException stopped) {
            Thread.currentThread().interrupt();
        } catch (IOException ignored) {
            // Closing the socket below also wakes up the reader.
        } finally { abort(); }
    }

    private void run() {
        int reason = 0;
        try (Socket plain = new Socket()) {
            raw = plain;
            if (closing) return;
            if (network == null) throw new IOException("Wi-Fi is unavailable");
            network.bindSocket(plain);
            plain.setTcpNoDelay(true);
            plain.connect(new InetSocketAddress(endpoint.address(), endpoint.port()), 6000);
            byte[] expected = saved == null ? endpoint.pin() : saved.pin();
            try (SSLSocket tls = PinnedTLS.upgrade(plain, expected)) {
                if (closing) return;
                var in = new DataInputStream(new BufferedInputStream(tls.getInputStream()));
                var out = new DataOutputStream(new BufferedOutputStream(tls.getOutputStream()));
                writer = new Thread(() -> writeLoop(out), "DeskMirror writer");
                writer.start();
                if (saved != null) {
                    byte[] proof = Arrays.copyOf(saved.token(), 48);
                    System.arraycopy(endpoint.run(), 0, proof, 32, 16);
                    send(new Wire.Packet(Wire.RESUME, proof));
                } else if (endpoint.ticket() != null) {
                    approved = true;
                    send(new Wire.Packet(Wire.QR, endpoint.ticket()));
                } else {
                    byte[] secret = SSLSockets.exportKeyingMaterial(tls, "EXPORTER-DeskMirror-v1", null, 4);
                    if (secret == null || secret.length != 4) throw new IOException("No comparison code");
                    String code = Endpoint.hex(secret);
                    send(new Wire.Packet(Wire.MATCH));
                    main.execute(() -> events.compare(this, code.substring(0, 4) + " " + code.substring(4)));
                }
                tls.setSoTimeout(saved == null ? 65000 : 15000);
                reason = listen(tls, in);
            }
        } catch (IOException | GeneralSecurityException | RuntimeException ignored) {
            // Never print handshake details, stream content or typed text.
        } finally {
            abort();
            int result = reason;
            main.execute(() -> events.ended(this, result));
        }
    }

    private int listen(SSLSocket tls, DataInputStream in) throws IOException {
        boolean ready = false;
        PairStore.Peer fresh = null;
        while (!closing) {
            Wire.Packet packet = Wire.read(in);
            switch (packet.kind()) {
                case Wire.CLOSE, Wire.REFUSED -> { return packet.kind(); }
                case Wire.FORGET -> { return ready ? Wire.FORGET : Wire.REFUSED; }
                case Wire.PAIRED -> {
                    if (ready || saved != null || fresh != null || !approved) return Wire.REFUSED;
                    fresh = new PairStore.Peer(endpoint.pin(), packet.body());
                }
                case Wire.READY -> {
                    if (ready || (fresh == null && saved == null)
                            || !Arrays.equals(endpoint.run(), packet.body())) return Wire.REFUSED;
                    ready = true;
                    tls.setSoTimeout(20000);
                    PairStore.Peer record = fresh;
                    main.execute(() -> events.online(this, record));
                }
                case Wire.PING -> {
                    if (!ready) return Wire.REFUSED;
                    send(new Wire.Packet(Wire.PONG));
                }
                case Wire.STOP, Wire.GESTURE, Wire.KEY, Wire.TEXT -> {
                    if (!ready || !inbound.tryAcquire()) return Wire.REFUSED;
                    main.execute(() -> {
                        try { if (!closing) events.command(this, packet); }
                        finally { inbound.release(); }
                    });
                }
                default -> { return Wire.REFUSED; }
            }
        }
        return Wire.CLOSE;
    }
}
