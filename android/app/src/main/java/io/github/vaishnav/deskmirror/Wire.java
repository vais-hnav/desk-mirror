package io.github.vaishnav.deskmirror;

import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.net.ProtocolException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;

final class Wire {
    static final int QR = 1, MATCH = 2, RESUME = 3, CONFIRM = 4, PAIRED = 5, READY = 6,
            REFUSED = 7, PING = 8, PONG = 9, FORGET = 10, CLOSE = 11;
    static final int START = 16, VIDEO = 17, AUDIO = 18, END = 19, STOP = 20, NOTICE = 21;
    static final int GESTURE = 32, KEY = 33, TEXT = 34;
    static final int LIMIT = 4 * 1024 * 1024;

    private Wire() {}

    record Packet(int kind, byte[] body) {
        Packet(int kind) { this(kind, new byte[0]); }

        void write(DataOutputStream out) throws IOException {
            validate(kind, body);
            out.writeInt(body.length + 1);
            out.writeByte(kind);
            out.write(body);
        }
    }

    static Packet read(DataInputStream in) throws IOException {
        int length = in.readInt();
        if (length < 1 || length > LIMIT) throw new ProtocolException("Invalid frame size");
        int kind = in.readUnsignedByte();
        byte[] body = new byte[length - 1];
        in.readFully(body);
        validate(kind, body);
        return new Packet(kind, body);
    }

    private static void validate(int kind, byte[] body) throws IOException {
        int n = body.length;
        ByteBuffer b = ByteBuffer.wrap(body);
        boolean valid = switch (kind) {
            case QR, PAIRED -> n == 32;
            case RESUME -> n == 48;
            case READY -> n == 16;
            case MATCH, CONFIRM, REFUSED, PING, PONG, FORGET, CLOSE, END, STOP -> n == 0;
            case START -> n == 13 && b.getInt(0) != 0 && dimension(b.getInt(4))
                    && dimension(b.getInt(8)) && (body[12] & 0xfc) == 0;
            case VIDEO -> n > 0 && n < LIMIT;
            case AUDIO -> n >= 4 && n <= 8192 && n % 4 == 0;
            case NOTICE -> n == 1 && body[0] >= 1 && body[0] <= 4;
            case GESTURE -> n == 14 && b.getInt(0) != 0
                    && b.getShort(12) > 0 && b.getShort(12) <= 1500;
            case KEY -> n == 5 && b.getInt(0) != 0 && body[4] >= 1 && body[4] <= 9;
            case TEXT -> {
                if (n < 5 || n > 4100 || b.getInt(0) == 0) yield false;
                b.position(4);
                StandardCharsets.UTF_8.newDecoder().decode(b);
                yield true;
            }
            default -> false;
        };
        if (!valid) throw new ProtocolException("Invalid frame");
    }

    private static boolean dimension(int value) { return value > 0 && value <= 8192; }
}
