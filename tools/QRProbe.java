package io.github.vaishnav.deskmirror;

import java.awt.RenderingHints;
import java.awt.image.BufferedImage;
import java.io.File;
import java.nio.ByteBuffer;
import javax.imageio.ImageIO;

/** Feed a real SwiftUI rendering to the phone's scanner through synthetic Y planes.
 * The renderer doesn't choose the expected plaintext or the transformations here. */
public final class QRProbe {
    private static final String EXPECTED = "DM1|192.168.10.11|53120|" + "9ab1".repeat(16)
            + "|" + "7130".repeat(8) + "|" + "af38".repeat(16);

    public static void main(String[] args) throws Exception {
        var image = ImageIO.read(new File(args[0]));
        if (image.getWidth() != 444 || image.getHeight() != 444) throw new AssertionError("Wrong render size");
        int mixed = 0;
        for (int color : image.getRGB(15, 15, 414, 414, null, 0, 414)) {
            int value = color & 255;
            if (value > 32 && value < 223) mixed++;
        }
        if (mixed != 0) throw new AssertionError("Interpolated module pixels: " + mixed);
        int[] widths = {440, 400, 320, 280, 256, 240, 224, 210, 200, 192, 185, 170, 160, 148, 140, 130, 120, 110};
        int passed = 0;
        for (int width : widths) {
            var resized = new BufferedImage(width, width, BufferedImage.TYPE_INT_RGB);
            var context = resized.createGraphics();
            context.setRenderingHint(RenderingHints.KEY_INTERPOLATION, RenderingHints.VALUE_INTERPOLATION_BILINEAR);
            context.drawImage(image, 0, 0, width, width, null);
            context.dispose();
            for (int angle = 0; angle < 4; angle++) {
                int stride = width + 27, offset = 13;
                var pixels = ByteBuffer.allocate(offset + (width - 1) * stride + width);
                pixels.position(offset);
                for (int y = 0; y < width; y++) {
                    for (int x = 0; x < width; x++) {
                        int u = switch (angle) { case 0 -> x; case 1 -> y; case 2 -> width - 1 - x; default -> width - 1 - y; };
                        int v = switch (angle) { case 0 -> y; case 1 -> width - 1 - x; case 2 -> width - 1 - y; default -> x; };
                        pixels.put(offset + y * stride + x, (byte) resized.getRGB(u, v));
                    }
                }
                try {
                    String result = InvitationScanner.decode(pixels, width, width, stride, 1);
                    if (!result.equals(EXPECTED) || pixels.position() != offset) throw new AssertionError("Wrong decode");
                    passed++;
                } catch (Exception failure) {
                    throw new AssertionError("Failed at " + width + " pixels and " + (angle * 90) + " degrees", failure);
                }
            }
        }
        System.out.println("Sharp QR rendering and " + passed + " exact scanner round trips passed");
    }
}
