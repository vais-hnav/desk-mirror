package io.github.vaishnav.deskmirror;

import java.net.InetAddress;
import java.net.UnknownHostException;
import java.util.Arrays;
import java.util.regex.Pattern;

/** Only numeric LAN addresses are usable. Pairing never resolves a hostname from a QR code. */
record Endpoint(InetAddress address, int port, byte[] pin, byte[] run, byte[] ticket) {
    private static final Pattern HEX = Pattern.compile("[0-9a-f]{1,64}");

    Endpoint {
        if (address.getAddress().length != 4 || !(address.isSiteLocalAddress() || address.isLinkLocalAddress())
                || port < 1 || port > 65535 || pin.length != 32 || run.length != 16
                || ticket != null && ticket.length != 32) {
            throw new IllegalArgumentException("Invalid local endpoint");
        }
    }

    static Endpoint fromQR(String value) {
        if (value == null || value.length() > 220) throw new IllegalArgumentException();
        String[] parts = value.split("\\|", -1);
        if (parts.length != 6 || !parts[0].equals("DM1") || !parts[2].matches("[1-9][0-9]{0,4}"))
            throw new IllegalArgumentException();
        String[] ip = parts[1].split("\\.", -1);
        if (ip.length != 4) throw new IllegalArgumentException();
        byte[] address = new byte[4];
        for (int i = 0; i < ip.length; i++) {
            if (!ip[i].matches("0|[1-9][0-9]{0,2}") || Integer.parseInt(ip[i]) > 255)
                throw new IllegalArgumentException();
            address[i] = (byte) Integer.parseInt(ip[i]);
        }
        try {
            return new Endpoint(InetAddress.getByAddress(address), Integer.parseInt(parts[2]),
                    unhex(parts[3], 32), unhex(parts[4], 16), unhex(parts[5], 32));
        } catch (UnknownHostException impossible) {
            throw new IllegalArgumentException(impossible);
        }
    }

    static byte[] unhex(String hex, int length) {
        if (hex.length() != length * 2 || !HEX.matcher(hex).matches()) throw new IllegalArgumentException();
        byte[] result = new byte[length];
        for (int i = 0; i < length; i++) result[i] = (byte) Integer.parseInt(hex, i * 2, i * 2 + 2, 16);
        return result;
    }

    String displayName() { return "DeskMirror " + hex(Arrays.copyOf(pin, 3)); }

    static String hex(byte[] value) {
        StringBuilder text = new StringBuilder();
        for (byte b : value) {
            text.append("0123456789ABCDEF".charAt((b >>> 4) & 15));
            text.append("0123456789ABCDEF".charAt(b & 15));
        }
        return text.toString();
    }
}
