package io.github.vaishnav.deskmirror;

import org.junit.Test;
import static org.junit.Assert.*;

public class EndpointTest {
    private static final String ONE = "aa".repeat(32);
    private static final String QR = "DM1|192.168.1.12|55443|" + ONE + "|" + "01".repeat(16) + "|" + ONE;

    @Test public void restrictQR() {
        Endpoint parsed = Endpoint.fromQR(QR);
        assertEquals(55443, parsed.port());
        assertEquals("DeskMirror AAAAAA", parsed.displayName());
        for (String host : new String[] {"example.org", "127.0.0.1", "8.8.8.8", "192.168.01.4",
                "192.168.1.999", "224.1.2.3", "192.168.1.5|8", "0.0.0.0", "10.0.1"}) {
            assertThrows(IllegalArgumentException.class, () -> Endpoint.fromQR(QR.replace("192.168.1.12", host)));
        }
        for (String value : new String[] {QR + "|", QR.replace("55443", "65536"),
                QR.replace("55443", "0"), QR.replace("aa", "xx"), QR.substring(0, QR.length()-2)}) {
            assertThrows(IllegalArgumentException.class, () -> Endpoint.fromQR(value));
        }
    }

    @Test public void freshLaunchRequiresFreshPhoneSession() {
        var window = new SessionWindow();
        var original = Endpoint.fromQR(QR);
        var reopened = Endpoint.fromQR(QR.replace("01".repeat(16), "02".repeat(16)));
        assertEquals(SessionWindow.Decision.IGNORE, window.evaluate(original, new byte[32]));
        assertEquals(SessionWindow.Decision.TRY, window.evaluate(original, original.pin()));
        window.opened(original.pin(), original.run(), true);
        assertEquals(SessionWindow.Decision.TRY, window.evaluate(original, original.pin()));
        assertEquals(SessionWindow.Decision.REOPEN, window.evaluate(reopened, original.pin()));
        assertEquals(SessionWindow.Decision.TRY, new SessionWindow().evaluate(reopened, original.pin()));
    }
}
