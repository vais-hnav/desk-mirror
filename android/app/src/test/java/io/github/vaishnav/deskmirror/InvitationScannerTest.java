package io.github.vaishnav.deskmirror;

import java.nio.ByteBuffer;
import org.junit.Test;
import static org.junit.Assert.*;

public class InvitationScannerTest {
    @Test public void invalidCameraPlaneIsRejectedBeforeAllocationOrReading() {
        var plane = ByteBuffer.allocate(2048);
        plane.position(1);
        for (int[] shape : new int[][] {
                {64, 32, 64, 1}, {64, 31, 65, 2}, {64, 32, 63, 1},
                {1, Integer.MAX_VALUE, Integer.MAX_VALUE, 1}, {0, 1, 1, 1}, {3, -1, 3, 1}}) {
            assertThrows(IllegalArgumentException.class, () ->
                    InvitationScanner.decode(plane, shape[0], shape[1], shape[2], shape[3]));
            assertEquals(1, plane.position());
        }
    }
}
