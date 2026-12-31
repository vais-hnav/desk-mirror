package io.github.vaishnav.deskmirror;

import java.io.IOException;
import java.util.Arrays;
import org.junit.Test;
import static org.junit.Assert.*;

public class QuickConnectTest {
    private static final byte[] PIN = new byte[32], RUN = new byte[16];

    @Test public void preferencesFollowThePeerAndReadOlderPairings() throws IOException {
        byte[] token = new byte[32];
        Arrays.fill(token, (byte) 42);
        for (byte value = 0; value < 4; value++) {
            var choice = new ShareChoices((value & 1) != 0, (value & 2) != 0);
            byte[] data = new PairStore.Peer(PIN, token, choice).encode();
            assertEquals(65, data.length);
            assertEquals(value, data[64]);
            var decoded = PairStore.Peer.decode(data);
            assertArrayEquals(PIN, decoded.pin());
            assertArrayEquals(token, decoded.token());
            assertEquals(choice, decoded.choices());
            var legacy = PairStore.Peer.decode(Arrays.copyOf(data, 64));
            assertEquals(ShareChoices.VIEW_ONLY, legacy.choices());
            assertArrayEquals(token, legacy.token());
            data[64] = (byte) 0x80;
            assertThrows(IOException.class, () -> PairStore.Peer.decode(data));
        }
        assertThrows(IOException.class, () -> PairStore.Peer.decode(new byte[63]));
        assertThrows(IOException.class, () -> PairStore.Peer.decode(new byte[66]));
        assertEquals(ShareChoices.VIEW_ONLY, new PairStore.Peer(PIN, token).choices());
    }

    @Test public void preferencesOnlyNarrowWhenPermissionsChange() {
        for (int request = 0; request < 4; request++) {
            for (int grant = 0; grant < 4; grant++) {
                var wanted = ShareChoices.fromFlags((byte) request);
                var actual = wanted.available((grant & 1) != 0, (grant & 2) != 0);
                assertEquals(request & grant, actual.flags());
            }
        }
    }

    @Test public void oneForegroundPromptOnlyForReturningSession() {
        var first = new SessionWindow();
        assertFalse(first.takePrompt(true, true));
        first.opened(PIN, RUN, false);
        assertFalse(first.takePrompt(true, true));
        first.opened(PIN, RUN, true);
        assertFalse(first.takePrompt(true, true));

        var next = new SessionWindow();
        next.opened(PIN, RUN, true);
        assertFalse(next.takePrompt(false, false));
        assertFalse(next.takePrompt(false, true));
        assertFalse(next.takePrompt(true, false));
        assertTrue(next.takePrompt(true, true));
        assertFalse(next.takePrompt(true, true));
        next.opened(PIN, RUN, true);
        assertFalse(next.takePrompt(true, true));
    }
}
