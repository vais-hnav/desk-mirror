package io.github.vaishnav.deskmirror;

import org.junit.Test;
import static org.junit.Assert.*;

public class DisplayShapeTest {
    @Test public void s24UltraQhdAndFhdProfiles() {
        for (int[] screen : new int[][] {{1440, 3120}, {1080, 2340}, {720, 1560}}) {
            var portrait = new DisplayShape(7, screen[0], screen[1], 0);
            var landscape = new DisplayShape(8, screen[1], screen[0], 1);
            assertEquals(new DisplayShape.Size(720, 1560), portrait.scaled(1600));
            assertEquals(new DisplayShape.Size(1560, 720), landscape.scaled(1600));
            assertEquals(2, portrait.start(false, true, false).body()[12]);
            assertEquals(7, portrait.start(true, true, true).body()[12]);
            assertEquals(4, landscape.start(false, false, true).body()[12]);
        }
    }

    @Test public void onlyUltraModelsRequestTheLifeSizeBody() {
        for (String id : new String[] {"SM-S928B", "SM-S928U1", "SM-S928N", "SC-52E", "SCG26"})
            assertTrue(DisplayShape.isUltra(id));
        for (String id : new String[] {"SM-S921B", "SM-S938U", "SM-S918B", "unknown", ""})
            assertFalse(DisplayShape.isUltra(id));
    }

    @Test public void alignedAndRotationSymmetric() {
        for (int width = 360; width < 2100; width += 17) {
            for (int height = width; height <= 4000; height += 127) {
                var size = new DisplayShape(1, width, height, 0).scaled(1600);
                assertTrue(size.width() % 8 == 0 && size.height() % 8 == 0);
                assertTrue(size.height() <= 1600 && size.height() <= height);
                assertTrue(Math.abs(size.width() * 1.0 / size.height() - width * 1.0 / height) <= 4.1 / size.height());
                assertEquals(size.width(), new DisplayShape(1, height, width, 1).scaled(1600).height());
            }
        }
        assertThrows(IllegalArgumentException.class, () -> new DisplayShape(0, 720, 1560, 0));
    }
}
