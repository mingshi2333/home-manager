#!/usr/bin/env python3
import os
import shutil
import subprocess
import sys


def replace_once(content: str, old: str, new: str, label: str) -> str:
    if old not in content:
        raise RuntimeError(f"[bluemail-patch] expected anchor not found for {label}")
    return content.replace(old, new, 1)


def main() -> None:
    if len(sys.argv) < 2:
        print("Usage: bluemail-patch.py <path_to_app.asar> [path_to_asar_bin]", file=sys.stderr)
        sys.exit(1)

    asar_file = os.path.abspath(sys.argv[1])
    asar_bin = sys.argv[2] if len(sys.argv) > 2 else (shutil.which("asar") or "asar")

    print(f"[bluemail-patch] Patching {asar_file} using {asar_bin}...")
    work_dir = os.path.join(os.path.dirname(asar_file), "asar_extracted_tmp")
    if os.path.exists(work_dir):
        shutil.rmtree(work_dir)

    try:
        # 1. Extract app.asar
        subprocess.run([asar_bin, "extract", asar_file, work_dir], check=True)

        paplay_bin = os.environ.get("PAPLAY_BIN", "paplay")

        # 2. Patch node_modules/sound-play/build/main.js
        # Prefer host PipeWire (pw-play), falling back to Nix-store paplay (MP3-capable via libsndfile).
        # Use execFile instead of a shell command, and never fall back to aplay (PCM/WAV only).
        sound_play_path = os.path.join(work_dir, "node_modules", "sound-play", "build", "main.js")
        if not os.path.exists(sound_play_path):
            raise RuntimeError(f"[bluemail-patch] missing expected file: {sound_play_path}")

        print("[bluemail-patch] Patching sound-play build/main.js for Linux audio support...")
        with open(sound_play_path, "w", encoding="utf-8") as f:
            f.write(
                f"""const {{ execFile }} = require('child_process');
const execFilePromise = require('util').promisify(execFile);

const clampVolume = (volume) => {{
  const numeric = Number(volume);
  if (!Number.isFinite(numeric)) return 0.5;
  return Math.max(0, Math.min(1, numeric));
}};

const playLinux = async (filePath, volume) => {{
  const normalized = clampVolume(volume);
  const pulseVolume = String(Math.round(normalized * 65536));
  const candidates = [
    ['pw-play', ['--volume', String(normalized), filePath]],
    [{paplay_bin!r}, ['--volume=' + pulseVolume, filePath]],
    ['paplay', ['--volume=' + pulseVolume, filePath]],
  ];
  let lastError;
  for (const [cmd, args] of candidates) {{
    try {{
      await execFilePromise(cmd, args);
      return;
    }} catch (err) {{
      lastError = err;
    }}
  }}
  if (lastError) throw lastError;
}};

module.exports = {{
  play: async (filePath, volume = 0.5) => {{
    try {{
      if (process.platform === 'darwin') {{
        await execFilePromise('afplay', [filePath, '-v', String(Math.min(2, 2 * clampVolume(volume)))]);
      }} else if (process.platform === 'win32') {{
        const escaped = String(filePath).replace(/'/g, "''");
        const script =
          `Add-Type -AssemblyName presentationCore;` +
          `$p = New-Object system.windows.media.mediaplayer;` +
          `$p.open('${{escaped}}'); $p.Volume = ${{clampVolume(volume)}}; $p.Play();` +
          `Start-Sleep 1; Start-Sleep -s $p.NaturalDuration.TimeSpan.TotalSeconds; Exit;`;
        await execFilePromise('powershell', ['-c', script]);
      }} else {{
        await playLinux(filePath, volume);
      }}
    }} catch (err) {{
      console.error('sound-play error:', err);
    }}
  }},
}};
"""
            )

        # 3. Patch main.js
        main_js_path = os.path.join(work_dir, "main.js")
        if not os.path.exists(main_js_path):
            raise RuntimeError(f"[bluemail-patch] missing expected file: {main_js_path}")

        print("[bluemail-patch] Patching main.js for notification sound IPC...")
        with open(main_js_path, "r", encoding="utf-8") as f:
            main_js = f.read()

        old_play_sound = "ipcMain.on('play-email-sound', async (event, payload) => {"
        new_play_sound = """let lastNotificationSoundTime = 0;
function playNewMailNotificationSound() {
  const now = Date.now();
  if (now - lastNotificationSoundTime < 1000) return;
  lastNotificationSoundTime = now;
  try {
    const soundPath = path.join(
      path.dirname(app.getAppPath()),
      'assets',
      'notifications',
      'new_mail.mp3',
    );
    sound.play(soundPath);
  } catch (err) {
    log.error('Failed to play notification sound:', err);
  }
}

ipcMain.on('play-notification-sound', async () => {
  playNewMailNotificationSound();
});

ipcMain.on('play-email-sound', async (event, payload) => {
  if (payload === 'new_mail') {
    playNewMailNotificationSound();
    return;
  }"""
        main_js = replace_once(main_js, old_play_sound, new_play_sound, "main.js play-email-sound")

        old_send_notif = """function sendNotification(emailPayload) {
  log.log('[sendNotification] -------------------');
  if (!ToastNotification) {
    log.log('[sendNotification]  no ToastNotification');
    return;
  }"""
        new_send_notif = """function sendNotification(emailPayload) {
  log.log('[sendNotification] -------------------');
  if (!ToastNotification) {
    log.log('[sendNotification]  no ToastNotification (fallback playing sound)');
    if (!focused) {
      playNewMailNotificationSound();
    }
    return;
  }"""
        main_js = replace_once(main_js, old_send_notif, new_send_notif, "main.js sendNotification")

        with open(main_js_path, "w", encoding="utf-8") as f:
            f.write(main_js)

        # 4. Patch preload.js (resilient to webpack minification changes)
        preload_js_path = os.path.join(work_dir, "preload.js")
        if not os.path.exists(preload_js_path):
            raise RuntimeError(f"[bluemail-patch] missing expected file: {preload_js_path}")

        print("[bluemail-patch] Patching preload.js for Notification hook and sound IPC...")
        with open(preload_js_path, "r", encoding="utf-8") as f:
            preload_js = f.read()

        preload_js = replace_once(
            preload_js,
            "const {contextBridge, ipcRenderer, shell} = require('electron');",
            "const {contextBridge, ipcRenderer, shell, webFrame} = require('electron');",
            "preload.js electron import",
        )
        preload_js = replace_once(
            preload_js,
            "playEmailSound: (payload) => ipcRenderer.send('play-email-sound',payload),",
            "playEmailSound: (payload) => ipcRenderer.send('play-email-sound',payload),\n"
            "  playNotificationSound: () => ipcRenderer.send('play-notification-sound'),",
            "preload.js playEmailSound bridge",
        )

        hook_code = """
try {
  webFrame.executeJavaScript(`
    (function() {
      try {
        const OrigNotification = window.Notification;
        if (OrigNotification && !OrigNotification._soundHooked) {
          class SoundNotification extends OrigNotification {
            constructor(title, options) {
              super(title, options);
              try {
                if (!options || !options.silent) {
                  if (window.electron && window.electron.playNotificationSound) {
                    window.electron.playNotificationSound();
                  } else if (window.electron && window.electron.playEmailSound) {
                    window.electron.playEmailSound('new_mail');
                  }
                }
              } catch (e) {
                console.error('Notification sound hook trigger error:', e);
              }
            }
          }
          SoundNotification._soundHooked = true;
          Object.assign(SoundNotification, OrigNotification);
          if (OrigNotification.permission) {
            Object.defineProperty(SoundNotification, 'permission', {
              get: () => OrigNotification.permission,
              configurable: true,
            });
          }
          if (OrigNotification.requestPermission) {
            SoundNotification.requestPermission = OrigNotification.requestPermission.bind(OrigNotification);
          }
          window.Notification = SoundNotification;
        }
      } catch (err) {
        console.error('Notification sound hook setup error:', err);
      }
    })();
  `);
} catch (e) {
  console.error('webFrame setup error:', e);
}
"""
        preload_js += hook_code
        with open(preload_js_path, "w", encoding="utf-8") as f:
            f.write(preload_js)

        # 5. Repack into app.asar atomically
        print("[bluemail-patch] Repacking app.asar...")
        temp_repacked = asar_file + ".new"
        subprocess.run([asar_bin, "pack", work_dir, temp_repacked], check=True)
        os.replace(temp_repacked, asar_file)
        print("[bluemail-patch] Patching completed successfully.")
    finally:
        if os.path.exists(work_dir):
            shutil.rmtree(work_dir)


if __name__ == "__main__":
    main()
