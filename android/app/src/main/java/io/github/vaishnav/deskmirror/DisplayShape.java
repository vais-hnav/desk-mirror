package io.github.vaishnav.deskmirror;

import java.nio.ByteBuffer;

/** Logical display coordinates are separate from downscaled encoder dimensions. */
record DisplayShape(int generation, int width, int height, int rotation) {
    DisplayShape {
        if (generation == 0 || width < 1 || height < 1 || width > 8192 || height > 8192)
            throw new IllegalArgumentException("Invalid display");
    }

    static boolean isUltra(String model) {
        return model.startsWith("SM-S928") || model.equals("SC-52E") || model.equals("SCG26");
    }

    Wire.Packet start(boolean control, boolean audio, boolean ultra) {
        // Only a presentation hint. Never transmit the device name or model string.
        byte flags = (byte) ((control ? 1 : 0) | (audio ? 2 : 0) | (ultra ? 4 : 0));
        return new Wire.Packet(Wire.START, ByteBuffer.allocate(13).putInt(generation)
                .putInt(width).putInt(height).put(flags).array());
    }

    record Size(int width, int height) {}

    /** Prefer an exact aspect ratio within 10% of the requested maximum.
     * Eight-pixel alignment keeps common hardware surface encoders happy. */
    Size scaled(int limit) {
        int longer = Math.max(width, height), shorter = Math.min(width, height);
        int cap = Math.min(longer, limit) / 8 * 8;
        if (cap < 64) throw new IllegalArgumentException("Display too small");
        int bestLong = cap, bestShort = 0;
        double best = Double.POSITIVE_INFINITY;
        for (int side = cap; side >= cap * 0.9; side -= 8) {
            int across = Math.round(side * (float) shorter / longer / 8) * 8;
            double error = Math.abs((double) across / side - (double) shorter / longer);
            if (error < best) {
                best = error;
                bestShort = across;
                bestLong = side;
            }
        }
        if (bestShort < 64) throw new IllegalArgumentException("Unsupported aspect ratio");
        return width >= height ? new Size(bestLong, bestShort) : new Size(bestShort, bestLong);
    }
}
