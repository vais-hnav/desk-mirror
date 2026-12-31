package io.github.vaishnav.deskmirror;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;

/** This decoder has no side effects. Passing the network parser alone must
 * never authorize a gesture on a different screen or a later sharing session. */
sealed interface RemoteInput {
    record Stroke(int x0, int y0, int x1, int y1, int duration) implements RemoteInput {}
    record Key(int code) implements RemoteInput {}
    record Text(String value) implements RemoteInput {}

    static RemoteInput authorize(Wire.Packet packet, DisplayShape target, boolean enabled, boolean unlocked) {
        if (target == null || !enabled || !unlocked || packet.body().length < 5) return null;
        ByteBuffer data = ByteBuffer.wrap(packet.body());
        if (data.getInt() != target.generation()) return null;
        return switch (packet.kind()) {
            case Wire.GESTURE -> new Stroke(pixel(data, target.width()), pixel(data, target.height()),
                    pixel(data, target.width()), pixel(data, target.height()), data.getShort());
            case Wire.KEY -> new Key(data.get());
            case Wire.TEXT -> new Text(StandardCharsets.UTF_8.decode(data).toString());
            default -> null;
        };
    }

    private static int pixel(ByteBuffer data, int length) {
        int position = Short.toUnsignedInt(data.getShort());
        return (position * (length - 1) + 32767) / 65535;
    }
}
