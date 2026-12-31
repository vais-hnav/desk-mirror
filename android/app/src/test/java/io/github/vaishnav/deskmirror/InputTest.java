package io.github.vaishnav.deskmirror;

import android.text.InputType;
import java.nio.ByteBuffer;
import org.junit.Test;
import static org.junit.Assert.*;

public class InputTest {
    private static Wire.Packet stroke(int generation, int a, int b, int c, int d) {
        return new Wire.Packet(Wire.GESTURE, ByteBuffer.allocate(14).putInt(generation)
                .putShort((short) a).putShort((short) b).putShort((short) c)
                .putShort((short) d).putShort((short) 180).array());
    }

    @Test public void boundsAndGates() {
        var screen = new DisplayShape(4, 1440, 3120, 0);
        var packet = stroke(4, 0, 65535, 65535, 0);
        assertEquals(new RemoteInput.Stroke(0,3119,1439,0,180),
                RemoteInput.authorize(packet, screen, true, true));
        assertNull(RemoteInput.authorize(packet, null, true, true));
        assertNull(RemoteInput.authorize(packet, screen, false, true));
        assertNull(RemoteInput.authorize(packet, screen, true, false));
        var rotated = new DisplayShape(5, 3120, 1440, 1);
        assertNull(RemoteInput.authorize(packet, rotated, true, true));
        assertEquals(new RemoteInput.Stroke(0,1439,3119,0,180),
                RemoteInput.authorize(stroke(5,0,65535,65535,0), rotated, true, true));
    }

    @Test public void everyNormalizedPositionIsMonotoneAndWithinHalfAPixel() {
        var screen = new DisplayShape(1, 1440, 3120, 0);
        int previous = 0;
        for (int i = 0; i <= 65535; i++) {
            var point = (RemoteInput.Stroke) RemoteInput.authorize(stroke(1,i,i,i,i), screen, true, true);
            assertTrue(point.x0() >= previous && point.x0() <= 1439);
            assertTrue(Math.abs(i * 1439.0 / 65535 - point.x0()) <= 0.5);
            assertTrue(Math.abs(i * 3119.0 / 65535 - point.y0()) <= 0.5);
            previous = point.x0();
        }
    }

    @Test public void typingAndNavigationRequireCurrentConsent() {
        var screen = new DisplayShape(99, 800, 1280, 0);
        var text = new Wire.Packet(Wire.TEXT, new byte[] {0,0,0,99, 0x41,(byte) 0xc3,(byte) 0xa9});
        var key = new Wire.Packet(Wire.KEY, new byte[] {0,0,0,99, 2});
        assertEquals(new RemoteInput.Text("Aé"), RemoteInput.authorize(text, screen, true, true));
        assertEquals(new RemoteInput.Key(2), RemoteInput.authorize(key, screen, true, true));
        assertNull(RemoteInput.authorize(text, screen, false, true));
        assertNull(RemoteInput.authorize(key, screen, true, false));
        assertTrue(ControlService.sensitive(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD));
        assertTrue(ControlService.sensitive(InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_VARIATION_PASSWORD));
        assertTrue(ControlService.sensitive(InputType.TYPE_NULL));
        assertFalse(ControlService.sensitive(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_WORDS));
    }
}
