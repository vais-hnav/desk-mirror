package io.github.vaishnav.deskmirror;

import java.util.Arrays;

/** Lives for one user-started service only. Neither this run ID nor sharing
 * permission may be recovered from storage or from a new Bonjour record. */
final class SessionWindow {
    enum Decision { TRY, IGNORE, REOPEN }
    private byte[] macRun;
    private byte[] activePin;

    void opened(byte[] pin, byte[] run) {
        macRun = run.clone();
        activePin = pin.clone();
    }

    Decision evaluate(Endpoint endpoint, byte[] savedPin) {
        if (savedPin == null || !Arrays.equals(savedPin, endpoint.pin())) return Decision.IGNORE;
        if (macRun != null && (!Arrays.equals(activePin, endpoint.pin())
                || !Arrays.equals(macRun, endpoint.run()))) return Decision.REOPEN;
        return Decision.TRY;
    }

    boolean hasConnected() { return macRun != null; }
}
