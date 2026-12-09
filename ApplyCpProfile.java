import android.os.IBinder;
import android.os.Parcel;

public class ApplyCpProfile {
    public static void main(String[] args) throws Exception {
        String api = "vendor.samsung.hardware.radio.bridge.ISehRadioBridge";
        IBinder bridge = (IBinder) Class.forName("android.os.ServiceManager")
                .getMethod("checkService", String.class).invoke(null, api + "/slot1");
        if (bridge == null || !api.equals(bridge.getInterfaceDescriptor())) {
            throw new IllegalStateException("Samsung radio bridge unavailable");
        }
        if (args.length == 1 && args[0].equals("--check")) {
            if (!bridge.pingBinder()) throw new IllegalStateException("Samsung radio bridge not responding");
            return;
        }
        Parcel request = Parcel.obtain();
        try {
            request.writeInterfaceToken(api);
            request.writeInt(0x510000 + (android.os.Process.myPid() & 0xffff));
            // based on S926BXXU5BYD9 RIL and S908BXXSPGZK3 modem
            request.writeByteArray(new byte[]{0x11, 0x78, 0, 5, 0});
            request.writeInt(0);
            if (!bridge.transact(2, request, null, IBinder.FLAG_ONEWAY)) {
                throw new IllegalStateException("Radio bridge declined the request");
            }
        } finally {
            request.recycle();
        }
    }
}
