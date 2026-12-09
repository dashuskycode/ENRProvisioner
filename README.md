# ENRProvisioner

A simple module that modifies the Exynos modem's operator lists via Samsung RIL and provides a daemon that automatically updates them when operators change.

# PRECAUTION

Whitelists, how they work and connect, and even whether they exist can differ between models and firmware versions, so the module may need some porting before you install it on a different model or, especially, a device with a different SoC. If you do not know what this module is for, you most probably do not need it. Everything you do to your device is *your* responsibility.

# Usage

## Tested devices

- Samsung S22 Ultra (tested with the GZK3 modem, LineageOS 24.0, and KSU)

## Install

ENRP reads the factory 5G operator lists from the phone's carrier profile in /optics. For any missing lists, it uses the copies bundled from profiles/ if the phone's model and modem firmware match. The bundled lists currently cover the S22 Ultra (SM-S908B) as an example.

If your CSC's carrier profile in /optics is missing the lists, e.g., in case of a custom ROM, put the four factory lists for your device in profiles/baseline and rebuild the ZIP. Use nsa.txt, dss.txt (NSA-DSS), sa.txt, and sa-dss.txt. Start each file with a comment, e.g. # BASELINE NSA SM-S908B S908BXXSPGZK3, using the mode, model, and full modem firmware version for that list. Each build bundles one set.  

### Method 1. Automatic

Just flash the ZIP via Magisk/KSU/... and reboot. ENRP will automatically detect both home and roaming operators and create the first profile. ENRP will generate a new profile when it detects changes to SIM operators or to operators.conf, if present. Changes will take effect after reboot.

### Method 2. Manual

This is for you if you want more control over which modes are allowed for specific operators, or if automatic mode didn't work for some reason.

Step 1. Find the operators you want to add

You can look them up here (https://en.wikipedia.org/wiki/List_of_5G_NR_networks#Commercial_deployments), but it's better to refer to the operator's instructions.

You will also need to identify and specify the roaming operator if you want to get 5G while roaming.

<details>
<summary>Click if you're unsure of the name of your home or roaming operator</summary>

```
Use this command to find your HPLMN (Home)
$ adb shell getprop gsm.sim.operator.numeric
Use this command to find your VPLMN (Roaming)
$ adb shell getprop gsm.operator.numeric
```

You can google this number or use a service like https://mcc-mnc.net to look up the operator's name.
</details>

Step 2. Copy the example or create an operators.conf file

Both the installer and the listener read the operator list from /data/adb/enrp/operators.conf. The file uses this format.

```
operator_code desired_lists
operator_code2 desired_lists2
```

```
22001 nsa,nsa-dss # e.g. for Yettel, which uses DSS (frequencies in the DSS column) and NSA (light mint green background (#bbffdd) in the frequency table)
26207 sa,sa-dss # e.g. for O2, which uses DSS (frequencies in the DSS column) and SA (light green background (#9eff9e) in the frequency table)
26223 sa,nsa # e.g. for 1&1, which supports both SA and NSA
```

Step 3. Flash via Magisk/KSU/... and reboot.

Operators in operators.conf will be added only to the specified lists. Any entries already present in other factory lists will remain. Other operators will continue to be updated automatically. ENRP automatically detects changes to operators.conf and SIM states and prepares the profile in about 15 seconds if there are no further changes. Changes will take effect after reboot.

## Settings

The autodiscovery daemon has two settings in /data/adb/enrp/settings.conf.

ENRP_REBUILD_ON_SIM_STATE_CHANGE (defaults to 1) - Rebuilds the profile when you enable or disable a SIM in the SIM manager (has no effect if you build with ENRP_NO_AUTODISCOVERY=1)  
ENRP_REBUILD_ON_ROAMING (defaults to 1) - Rebuilds the profile when you enter or leave roaming (has no effect if you build with ENRP_NO_AUTODISCOVERY=1)

## Uninstall

On One UI, uninstalling the module through Magisk/KSU should be enough, but the profile may stick around after you uninstall the module, especially on custom ROMs. Uninstalling the module keeps the backup created during installation. Both GitHub Releases and build.sh provide the ..._restore.zip module, which restores the backed-up JSON after reboot using the same method ENRP used to replace it.

## Build

### Prerequisites

zip, unzip, curl, sha256sum  
JDK 17/21, Android SDK 35, Build Tools 35.0.0

### Customization

Available build flag

ENRP_NO_AUTODISCOVERY (defaults to 0) - Disables SIM autodiscovery and automatic profile rebuilding. You'll need to reflash the ZIP to update the profile.

### Process

Set ANDROID_SDK_ROOT=/path/to/android-sdk and set JAVA_HOME if needed, then run ./build.sh.

# License

MIT

