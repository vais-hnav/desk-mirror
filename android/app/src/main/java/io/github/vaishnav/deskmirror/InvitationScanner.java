package io.github.vaishnav.deskmirror;

import com.google.zxing.BinaryBitmap;
import com.google.zxing.PlanarYUVLuminanceSource;
import com.google.zxing.ReaderException;
import com.google.zxing.common.HybridBinarizer;
import com.google.zxing.qrcode.QRCodeReader;
import java.nio.ByteBuffer;

/** Consume only CameraX's Y plane. Android may pad rows or offset the first pixel. */
final class InvitationScanner {
    private InvitationScanner() {}

    static String decode(ByteBuffer plane, int width, int height, int rowStride, int pixelStride)
            throws ReaderException {
        if (pixelStride != 1 || width <= 0 || height <= 0 || rowStride < width
                || (long) width * height > 12_000_000
                || (height - 1L) * rowStride + width > plane.remaining()) {
            throw new IllegalArgumentException("Invalid camera plane");
        }
        byte[] pixels = new byte[width * height];
        ByteBuffer source = plane.duplicate();
        int base = source.position();
        for (int y = 0; y < height; y++) {
            source.position(base + y * rowStride);
            source.get(pixels, y * width, width);
        }
        var luma = new PlanarYUVLuminanceSource(pixels, width, height, 0, 0, width, height, false);
        var code = new QRCodeReader().decode(new BinaryBitmap(new HybridBinarizer(luma))).getText();
        Endpoint.fromQR(code);
        return code;
    }
}
