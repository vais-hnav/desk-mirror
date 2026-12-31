package io.github.vaishnav.deskmirror;

import java.io.*;
import java.net.Socket;
import java.util.Arrays;
import java.util.Base64;
import java.util.HexFormat;

/** A scripted phone on a real TLS socket. Golden frames below are literal bytes
 * from the protocol, independent of the Mac's transform and command encoder. */
public final class StreamProbe {
    private final DataInputStream input;
    private final DataOutputStream output;

    private StreamProbe(Socket connection) throws IOException {
        input = new DataInputStream(connection.getInputStream());
        output = new DataOutputStream(connection.getOutputStream());
    }

    private void send(int kind, byte[] payload) throws IOException {
        output.writeInt(payload.length + 1);
        output.writeByte(kind);
        output.write(payload);
        output.flush();
    }

    private byte[] next(int expected, int length) throws IOException {
        while (true) {
            int n = input.readInt();
            int kind = input.readUnsignedByte();
            if (kind == 8 && n == 1) {
                send(9, new byte[0]); // Keepalive on a busy machine.
                continue;
            }
            if (kind != expected || n != 1 + length) {
                throw new AssertionError("Expected type " + expected + ", got type " + kind + " size " + n);
            }
            byte[] data = new byte[length];
            input.readFully(data);
            return data;
        }
    }

    private void display(DisplayShape target, boolean control, byte[] frame) throws IOException {
        // Use the phone's real logical display descriptor, including the Ultra hint.
        target.start(control, false, true).write(output);
        send(17, frame);
    }

    private void expect(int kind, String hex, DisplayShape target, RemoteInput logical) throws IOException {
        byte[] expected = HexFormat.of().parseHex(hex);
        byte[] body = next(kind, expected.length);
        if (!Arrays.equals(expected, body)) throw new AssertionError("Unexpected input bytes for type " + kind);
        var packet = new Wire.Packet(kind, body);
        if (!logical.equals(RemoteInput.authorize(packet, target, true, true)))
            throw new AssertionError("Incorrect logical Android action");
        var old = new DisplayShape(target.generation() - 1, target.width(), target.height(), 0);
        if (RemoteInput.authorize(packet, old, true, true) != null
                || RemoteInput.authorize(packet, target, true, false) != null
                || RemoteInput.authorize(packet, target, false, true) != null
                || RemoteInput.authorize(packet, null, true, true) != null)
            throw new AssertionError("Input escaped the active authorized display");
    }

    private void exercise(byte[] portrait, byte[] landscape) throws IOException {
        send(1, TLSProbe.ticket);
        next(5, 32);
        if (!Arrays.equals(next(6, 16), TLSProbe.run)) throw new AssertionError("Wrong launch");

        var first = new DisplayShape(101, 720, 1560, 0);
        var live = new DisplayShape(102, 720, 1560, 0);
        var rotated = new DisplayShape(103, 1560, 720, 1);
        display(first, false, portrait);
        next(20, 0); // Any input from view-only mode fails this read.
        send(17, portrait); // An in-flight frame between Stop and End.
        send(19, new byte[0]);
        display(live, true, portrait);
        expect(32, "000000664000400040004000007d", live, new RemoteInput.Stroke(180, 390, 180, 390, 125));
        expect(33, "0000006601", live, new RemoteInput.Key(1));
        expect(34, "0000006657692d466920e29c93", live, new RemoteInput.Text("Wi-Fi ✓"));
        expect(33, "0000006602", live, new RemoteInput.Key(2));

        display(rotated, true, landscape);
        expect(32, "00000067bfff40004000bfff00fa", rotated, new RemoteInput.Stroke(1169, 180, 390, 539, 250));
        next(20, 0); // A stale gesture or keyboard command would be visible here.
        send(19, new byte[0]);
        send(17, landscape);
        send(21, new byte[]{1}); // Signal the final read barrier to the Mac.
        next(11, 0); // No input after Stop or End.
    }

    public static void main(String[] args) throws Exception {
        var lines = new BufferedReader(new InputStreamReader(System.in));
        TLSProbe.invitation(lines.readLine());
        byte[] portrait = Base64.getDecoder().decode(lines.readLine());
        byte[] landscape = Base64.getDecoder().decode(lines.readLine());
        try (var connection = TLSProbe.dial(TLSProbe.pin)) {
            new StreamProbe(connection).exercise(portrait, landscape);
        }
        System.out.println("TLS video, view-only isolation, exact phone input, rotation, Stop and Close passed");
    }
}
