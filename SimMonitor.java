import android.content.Context;
import android.os.Build;
import android.os.FileObserver;
import android.os.Handler;
import android.os.Looper;
import android.telephony.ServiceState;
import android.telephony.SubscriptionInfo;
import android.telephony.SubscriptionManager;
import android.telephony.TelephonyCallback;
import android.telephony.TelephonyManager;
import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.Executor;

@SuppressWarnings("deprecation")
public final class SimMonitor {
    private static final long SETTLE_MS = 3000;
    private final Handler handler = new Handler(Looper.myLooper());
    private final Executor executor = handler::post;
    private final Map<Integer, RadioListener> radios = new HashMap<>();
    private final File module;
    private final File settings;
    private final String installId;
    private final Runnable update = this::updateProfile;
    private SubscriptionManager subscriptions;
    private TelephonyManager phone;
    private SubscriptionManager.OnSubscriptionsChangedListener subscriptionListener;
    private FileObserver settingsObserver;
    private FileObserver moduleObserver;
    private boolean dynamic;

    private SimMonitor(File module, File settings) throws java.io.IOException {
        this.module = module;
        this.settings = settings;
        this.installId = new String(Files.readAllBytes(new File(module, "state-id").toPath()),
                StandardCharsets.UTF_8).trim();
    }

    private static Context context() throws Exception {
        Class<?> threadClass = Class.forName("android.app.ActivityThread");
        Object thread = threadClass.getMethod("systemMain").invoke(null);
        Class<?> manager = Class.forName("android.os.TelephonyServiceManager");
        Class<?> initializer = Class.forName("android.telephony.TelephonyFrameworkInitializer");
        if (initializer.getMethod("getTelephonyServiceManager").invoke(null) == null) {
            initializer.getMethod("setTelephonyServiceManager", manager)
                    .invoke(null, manager.getConstructor().newInstance());
        }
        return (Context) threadClass.getMethod("getSystemContext").invoke(thread);
    }

    private void subscribe() throws Exception {
        if (Build.VERSION.SDK_INT < 31) {
            throw new UnsupportedOperationException("TelephonyCallback requires Android 12");
        }
        Context context = context();
        subscriptions = context.getSystemService(SubscriptionManager.class);
        phone = context.getSystemService(TelephonyManager.class);
        refreshRadios();
        subscriptionListener = new SubscriptionManager.OnSubscriptionsChangedListener() {
            @Override public void onSubscriptionsChanged() {
                try {
                    refreshRadios();
                } catch (RuntimeException e) {
                    System.err.println("SIM subscriptions: " + e);
                }
                schedule();
            }
        };
        subscriptions.addOnSubscriptionsChangedListener(executor, subscriptionListener);
    }

    private void refreshRadios() {
        Set<Integer> active = new HashSet<>();
        List<SubscriptionInfo> activeSubscriptions = subscriptions.getActiveSubscriptionInfoList();
        if (activeSubscriptions == null) return;
        for (SubscriptionInfo info : activeSubscriptions) {
            int id = info.getSubscriptionId();
            active.add(id);
            if (!radios.containsKey(id)) {
                RadioListener listener = new RadioListener(phone.createForSubscriptionId(id));
                listener.phone.registerTelephonyCallback(executor, listener);
                radios.put(id, listener);
            }
        }
        for (int id : new ArrayList<>(radios.keySet())) {
            if (!active.contains(id)) {
                RadioListener listener = radios.remove(id);
                listener.phone.unregisterTelephonyCallback(listener);
            }
        }
    }

    private final class RadioListener extends TelephonyCallback implements TelephonyCallback.ServiceStateListener {
        final TelephonyManager phone;
        private String lastState;

        RadioListener(TelephonyManager phone) {
            this.phone = phone;
        }

        @Override public void onServiceStateChanged(ServiceState state) {
            String signature = state.getState() + "|" + state.getRoaming() + "|" + state.getOperatorNumeric();
            if (!signature.equals(lastState)) {
                lastState = signature;
                schedule();
            }
        }
    }

    private void schedule() {
        handler.removeCallbacks(update);
        handler.postDelayed(update, SETTLE_MS);
    }

    private boolean ownsState() {
        try {
            return !installId.isEmpty() && Files.readAllLines(new File(settings, "state.conf").toPath())
                    .contains("id=" + installId);
        } catch (java.io.IOException e) {
            return false;
        }
    }

    private void updateProfile() {
        if (!ownsState() || !module.isDirectory() || new File(module, "disable").exists()
                || new File(module, "remove").exists()) {
            Looper.myLooper().quitSafely();
            return;
        }
        try {
            int result = new ProcessBuilder("/system/bin/sh",
                    new File(module, "update-sim.sh").getPath(), dynamic ? "dynamic" : "static")
                    .inheritIO().start().waitFor();
            if (result != 0) {
                System.err.println("SIM profile update exited with status " + result);
            }
        } catch (Exception e) {
            System.err.println("SIM profile update: " + e);
        }
    }

    private void observeFiles() {
        int changes = FileObserver.CLOSE_WRITE | FileObserver.MOVED_TO
                | FileObserver.MOVED_FROM | FileObserver.DELETE;
        settingsObserver = new FileObserver(settings, changes) {
            @Override public void onEvent(int event, String name) {
                if ("state.conf".equals(name)) {
                    handler.post(() -> {
                        if (!ownsState()) Looper.myLooper().quitSafely();
                    });
                } else if ("operators.conf".equals(name) || "settings.conf".equals(name)) {
                    handler.post(SimMonitor.this::schedule);
                }
            }
        };
        moduleObserver = new FileObserver(module, FileObserver.CREATE | FileObserver.MOVED_TO
                | FileObserver.DELETE_SELF | FileObserver.MOVE_SELF) {
            @Override public void onEvent(int event, String name) {
                if ("disable".equals(name) || "remove".equals(name)
                        || (event & (FileObserver.DELETE_SELF | FileObserver.MOVE_SELF)) != 0) {
                    handler.post(() -> Looper.myLooper().quitSafely());
                }
            }
        };
        settingsObserver.startWatching();
        moduleObserver.startWatching();
    }

    private void close() {
        if (settingsObserver != null) settingsObserver.stopWatching();
        if (moduleObserver != null) moduleObserver.stopWatching();
        if (subscriptionListener != null) {
            subscriptions.removeOnSubscriptionsChangedListener(subscriptionListener);
            subscriptionListener = null;
        }
        for (RadioListener listener : radios.values()) listener.phone.unregisterTelephonyCallback(listener);
        radios.clear();
    }

    public static void main(String[] args) throws Exception {
        Looper.prepareMainLooper();
        SimMonitor monitor = new SimMonitor(new File(args[0]), new File(args[1]));
        if (!monitor.ownsState()) return;
        try {
            try {
                monitor.subscribe();
                monitor.dynamic = true;
                System.out.println("SIM callbacks registered");
            } catch (Exception e) {
                monitor.close();
                System.err.println("SIM callbacks unavailable; using static profile: " + e);
            }
            monitor.observeFiles();
            monitor.schedule();
            Looper.loop();
        } finally {
            monitor.close();
        }
    }
}
