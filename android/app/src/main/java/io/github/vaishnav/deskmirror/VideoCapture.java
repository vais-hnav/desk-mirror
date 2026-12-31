package io.github.vaishnav.deskmirror;

import android.media.*;
import android.os.Handler;
import android.view.Surface;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.util.function.Consumer;

/** Confined to the projection handler. The server emits Annex B H.264. */
final class VideoCapture extends MediaCodec.Callback {
    private final Consumer<Wire.Packet> output;
    private final Runnable failed;
    private MediaCodec encoder;
    private Surface surface;
    private boolean closed;
    final DisplayShape.Size size;

    VideoCapture(DisplayShape.Size size, Handler handler,
                 Consumer<Wire.Packet> output, Runnable failed) throws IOException {
        this.output = output;
        this.failed = failed;
        this.size = size;
        var format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, size.width(), size.height());
        format.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface);
        format.setInteger(MediaFormat.KEY_BIT_RATE, size.width() * size.height() > 900000 ? 5_000_000 : 3_000_000);
        format.setInteger(MediaFormat.KEY_FRAME_RATE, 30);
        format.setFloat(MediaFormat.KEY_MAX_FPS_TO_ENCODER, 30f);
        format.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1);
        format.setInteger(MediaFormat.KEY_MAX_B_FRAMES, 0);
        // Refresh a static screen so a receiver can resume after dropping a frame.
        format.setLong(MediaFormat.KEY_REPEAT_PREVIOUS_FRAME_AFTER, 500000L);
        try {
            encoder = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC);
            encoder.setCallback(this, handler);
            encoder.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE);
            surface = encoder.createInputSurface();
            encoder.start();
        } catch (RuntimeException | IOException e) {
            close();
            throw e;
        }
    }

    Surface surface() { return surface; }

    @Override public void onOutputBufferAvailable(MediaCodec codec, int index, MediaCodec.BufferInfo info) {
        if (closed) return;
        try {
            if (info.size == 0) return;
            ByteBuffer data = codec.getOutputBuffer(index);
            if (data == null || info.size < 0 || info.size >= Wire.LIMIT)
                throw new IllegalStateException("Invalid buffer");
            data.position(info.offset).limit(info.offset + info.size);
            byte[] bytes = new byte[info.size];
            data.get(bytes);
            output.accept(new Wire.Packet(Wire.VIDEO, bytes));
        } catch (RuntimeException error) { failed.run(); }
        finally {
            try { codec.releaseOutputBuffer(index, false); } catch (IllegalStateException ignored) { }
        }
    }

    @Override public void onOutputFormatChanged(MediaCodec codec, MediaFormat format) {
        if (closed) return;
        // Vendors differ on whether they also send BUFFER_FLAG_CODEC_CONFIG.
        // A duplicate SPS/PPS is harmless to the Mac parser.
        for (String name : new String[] {"csd-0", "csd-1"}) {
            ByteBuffer data = format.getByteBuffer(name);
            if (data == null || !data.hasRemaining()) continue;
            byte[] bytes = new byte[data.remaining()];
            data.duplicate().get(bytes);
            output.accept(new Wire.Packet(Wire.VIDEO, bytes));
        }
    }

    @Override public void onInputBufferAvailable(MediaCodec codec, int index) { }
    @Override public void onError(MediaCodec codec, MediaCodec.CodecException error) {
        if (!closed) failed.run();
    }

    void close() {
        closed = true;
        if (surface != null) surface.release();
        if (encoder != null) {
            try { encoder.stop(); } catch (IllegalStateException ignored) { }
            encoder.release();
        }
    }
}
