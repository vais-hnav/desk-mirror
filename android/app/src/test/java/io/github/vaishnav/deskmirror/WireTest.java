package io.github.vaishnav.deskmirror;

import static org.junit.Assert.*;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HexFormat;
import org.junit.Test;

public class WireTest {
    @Test public void sharedExamples() throws Exception {
        int count = 0;
        for (String line : Files.readAllLines(Path.of(System.getProperty("fixtures"), "wire.txt"))) {
            if (line.startsWith("#") || line.isBlank()) continue;
            count++;
            String[] fields = line.split(" ");
            byte[] data = HexFormat.of().parseHex(fields[1]);
            var in = new DataInputStream(new ByteArrayInputStream(data));
            if (fields[0].equals("bad")) {
                assertThrows(line, IOException.class, () -> Wire.read(in));
            } else {
                Wire.Packet packet = Wire.read(in);
                assertEquals(0, in.available());
                ByteArrayOutputStream bytes = new ByteArrayOutputStream();
                packet.write(new DataOutputStream(bytes));
                assertArrayEquals(data, bytes.toByteArray());
            }
        }
        assertTrue(count >= 30);
    }

    @Test public void sizesAndConcatenation() throws Exception {
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        DataOutputStream out = new DataOutputStream(bytes);
        assertThrows(IOException.class, () -> new Wire.Packet(Wire.VIDEO, new byte[Wire.LIMIT]).write(out));
        assertEquals(0, bytes.size());
        new Wire.Packet(Wire.PING).write(out);
        new Wire.Packet(Wire.VIDEO, new byte[Wire.LIMIT - 1]).write(out);
        new Wire.Packet(Wire.CLOSE).write(out);
        var in = new DataInputStream(new ByteArrayInputStream(bytes.toByteArray()));
        assertEquals(Wire.PING, Wire.read(in).kind());
        assertEquals(Wire.LIMIT - 1, Wire.read(in).body().length);
        assertEquals(Wire.CLOSE, Wire.read(in).kind());
        assertEquals(0, in.available());
    }
}
