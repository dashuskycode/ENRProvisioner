import java.nio.ByteBuffer;
import java.nio.ByteOrder;

// Samsung ril uses libc++ CityHash64
// this is the >64-byte branch from libc++ __functional/hash.h
final class ProfileHash {
    private static final long K1 = 0xb492b66fbe98f273L;
    private static final long MUL = 0x9ddfea08eb382d69L;

    private static long mix(long x) {
        return x ^ (x >>> 47);
    }

    private static long pair(long a, long b) {
        a = mix((a ^ b) * MUL);
        return mix((b ^ a) * MUL) * MUL;
    }

    private static void weak(ByteBuffer bytes, int i, long a, long b, long[] result) {
        a += bytes.getLong(i);
        long z = bytes.getLong(i + 24);
        b = Long.rotateRight(b + a + z, 21);
        long c = a;
        a += bytes.getLong(i + 8) + bytes.getLong(i + 16);
        result[0] = a + z;
        result[1] = b + Long.rotateRight(a, 44) + c;
    }

    static String of(byte[] payload) {
        int length = payload.length;
        if (length <= 64) {
            throw new IllegalArgumentException("Carrier payload must be longer than 64 bytes");
        }
        ByteBuffer bytes = ByteBuffer.wrap(payload).order(ByteOrder.LITTLE_ENDIAN);
        long x = bytes.getLong(length - 40);
        long y = bytes.getLong(length - 16) + bytes.getLong(length - 56);
        long z = pair(bytes.getLong(length - 48) + length, bytes.getLong(length - 24));
        long[] v = new long[2];
        long[] w = new long[2];
        weak(bytes, length - 64, length, z, v);
        weak(bytes, length - 32, y + K1, x, w);
        x = x * K1 + bytes.getLong(0);
        for (int i = 0; i < ((length - 1) & ~63); i += 64) {
            x = Long.rotateRight(x + y + v[0] + bytes.getLong(i + 8), 37) * K1;
            y = Long.rotateRight(y + v[1] + bytes.getLong(i + 48), 42) * K1;
            x ^= w[1];
            y += v[0] + bytes.getLong(i + 40);
            z = Long.rotateRight(z + w[0], 33) * K1;
            weak(bytes, i, v[1] * K1, x + w[0], v);
            weak(bytes, i + 32, z + w[1], y + bytes.getLong(i + 16), w);
            long oldZ = z;
            z = x;
            x = oldZ;
        }
        return Long.toUnsignedString(pair(pair(v[0], w[0]) + mix(y) * K1 + z,
                pair(v[1], w[1]) + x));
    }
}
