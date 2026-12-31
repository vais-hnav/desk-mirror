package io.github.vaishnav.deskmirror;

import android.annotation.SuppressLint;
import android.media.*;
import android.media.projection.MediaProjection;
import java.util.Arrays;
import java.util.function.Consumer;

/** Android playback capture only. Never fall back to a microphone source. */
final class PlaybackCapture {
    private static final int RATE = 48000;
    private static final int BLOCK = 960 * 4;
    private volatile boolean stopped;
    private final Thread worker;

    PlaybackCapture(MediaProjection projection, Consumer<Wire.Packet> send) {
        worker = new Thread(() -> run(projection, send), "DeskMirror playback");
    }

    void start() { worker.start(); }
    void stop() { stopped = true; worker.interrupt(); }

    @SuppressLint("MissingPermission") // The activity requests RECORD_AUDIO only for playback opt-in.
    private void run(MediaProjection projection, Consumer<Wire.Packet> send) {
        AudioRecord record = null;
        try {
            var config = new AudioPlaybackCaptureConfiguration.Builder(projection)
                    .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
                    .addMatchingUsage(AudioAttributes.USAGE_GAME)
                    .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN).build();
            var format = new AudioFormat.Builder().setSampleRate(RATE)
                    .setChannelMask(AudioFormat.CHANNEL_IN_STEREO)
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT).build();
            int minimum = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_STEREO,
                    AudioFormat.ENCODING_PCM_16BIT);
            record = new AudioRecord.Builder().setAudioPlaybackCaptureConfig(config)
                    .setAudioFormat(format).setBufferSizeInBytes(Math.max(minimum, BLOCK * 4)).build();
            if (stopped) return;
            record.startRecording();
            if (record.getRecordingState() != AudioRecord.RECORDSTATE_RECORDING)
                throw new IllegalStateException("Recording unavailable");
            while (!stopped) {
                byte[] pcm = new byte[BLOCK];
                int n = record.read(pcm, 0, BLOCK, AudioRecord.READ_BLOCKING);
                if (n <= 0 || n % 4 != 0) throw new IllegalStateException("Audio unavailable");
                if (!stopped) send.accept(new Wire.Packet(Wire.AUDIO, n == BLOCK ? pcm : Arrays.copyOf(pcm, n)));
            }
        } catch (RuntimeException denied) {
            if (!stopped) send.accept(new Wire.Packet(Wire.NOTICE, new byte[] {1}));
        } finally {
            if (record != null) record.release();
        }
    }
}
