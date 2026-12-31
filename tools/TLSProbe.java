package io.github.vaishnav.deskmirror;

import java.io.*;
import java.util.Arrays;
import java.util.HexFormat;
import java.net.*;
import javax.net.ssl.*;

/** A desktop JVM drives the companion's actual socket and wire code.
 * The Android UI, Wi-Fi discovery and capture API are outside this check. */
public class TLSProbe {
    static int port;
    static byte[] pin;
    static byte[] run;
    static byte[] ticket;
    static byte[] key;

    static SSLSocket dial(byte[] expected) throws Exception {
        Socket raw = new Socket("127.0.0.1", port);
        try {
            return PinnedTLS.upgrade(raw, expected);
        } catch (Exception e) {
            raw.close();
            throw e;
        }
    }

    static void send(Socket s, int kind, byte[] payload) throws Exception {
        new Wire.Packet(kind, payload).write(new DataOutputStream(s.getOutputStream()));
    }

    static byte[] receive(Socket s, int kind) throws Exception {
        var packet = Wire.read(new DataInputStream(s.getInputStream()));
        if (packet.kind() != kind) throw new AssertionError("Unexpected packet " + packet.kind());
        return packet.body();
    }

    static void resume(boolean stale) throws Exception {
        byte[] value = Arrays.copyOf(key, 48);
        System.arraycopy(run, 0, value, 32, 16);
        if (stale) value[47] ^= 1;
        try (var socket = dial(pin)) {
            send(socket, Wire.RESUME, value);
            if (stale) {
                receive(socket, Wire.REFUSED);
            } else {
                if (!Arrays.equals(run, receive(socket, Wire.READY))) throw new AssertionError();
                send(socket, Wire.FORGET, new byte[0]);
                receive(socket, Wire.FORGET);
            }
        }
    }

    static void invitation(String line) {
        String[] parts = line.split("\\|");
        port = Integer.parseInt(parts[2]);
        pin = HexFormat.of().parseHex(parts[3]);
        run = HexFormat.of().parseHex(parts[4]);
        ticket = HexFormat.of().parseHex(parts[5]);
    }

    public static void main(String[] args) throws Exception {
        invitation(new BufferedReader(new InputStreamReader(System.in)).readLine());
        try (var invalid = dial(new byte[32])) {
            throw new AssertionError("Accepted the wrong TLS certificate");
        } catch (SSLHandshakeException expected) { /* expected */ }
        Thread.sleep(150);
        try (var socket = dial(pin)) {
            send(socket, Wire.QR, ticket);
            key = receive(socket, Wire.PAIRED);
            if (!Arrays.equals(run, receive(socket, Wire.READY))) throw new AssertionError();
            send(socket, Wire.CLOSE, new byte[0]);
        }
        Thread.sleep(150);
        try (var socket = dial(pin)) {
            send(socket, Wire.QR, ticket);
            receive(socket, Wire.REFUSED);
        }
        resume(true);
        resume(false);
        try (var socket = dial(pin)) {
            byte[] value = Arrays.copyOf(key, 48);
            System.arraycopy(run, 0, value, 32, 16);
            send(socket, Wire.RESUME, value);
            receive(socket, Wire.REFUSED);
        }
        System.out.println("TLS pin, QR, replay rejection, stale launch, reconnect and forget passed");
    }
}
