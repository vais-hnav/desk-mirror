package io.github.vaishnav.deskmirror;

/** Preferences for this pairing only. A choice is never a MediaProjection grant. */
record ShareChoices(boolean audio, boolean control) {
    static final ShareChoices VIEW_ONLY = new ShareChoices(false, false);

    ShareChoices available(boolean audioPermission, boolean accessibility) {
        return new ShareChoices(audio && audioPermission, control && accessibility);
    }

    byte flags() { return (byte) ((audio ? 1 : 0) | (control ? 2 : 0)); }

    static ShareChoices fromFlags(byte value) {
        if ((value & ~3) != 0) throw new IllegalArgumentException("Invalid sharing choices");
        return new ShareChoices((value & 1) != 0, (value & 2) != 0);
    }
}
