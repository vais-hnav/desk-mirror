package io.github.vaishnav.deskmirror;

import java.util.Arrays;

/** Lives for one user-started service only. Neither this run ID nor sharing
 * permission may be recovered from storage or from a new Bonjour record. */
final class SessionWindow {
    enum Decision { TRY, IGNORE, REOPEN }
    private byte[] macRun;
    private byte[] activePin;
    private boolean promptPending;

    void opened(byte[] pin, byte[] run, boolean remembered) {
        promptPending = remembered && !hasConnected();
        macRun = run.clone();
        activePin = pin.clone();
    }

    // At most one automatic prompt for a deliberate phone launch. Never
    // prompt on Wi-Fi recovery, after cancellation or on a new pairing.
    boolean takePrompt(boolean visible, boolean unlocked) {
        if (!promptPending || !visible || !unlocked) return false;
        promptPending = false;
        return true;
    }

    Decision evaluate(Endpoint endpoint, byte[] savedPin) {
        if (savedPin == null || !Arrays.equals(savedPin, endpoint.pin())) return Decision.IGNORE;
        if (macRun != null && (!Arrays.equals(activePin, endpoint.pin())
                || !Arrays.equals(macRun, endpoint.run()))) return Decision.REOPEN;
        return Decision.TRY;
    }

    boolean hasConnected() { return macRun != null; }
}
