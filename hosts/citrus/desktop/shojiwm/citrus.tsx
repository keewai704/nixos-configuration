import {
  WINDOW_STATE_FULLSCREEN,
  WINDOW_STATE_RECT,
} from "./window-manager";

COMPOSITOR.env.apply({
  QT_QPA_PLATFORMTHEME: "kde",
  UNION_STYLE_NAME: "m3e",
});
COMPOSITOR.env.publish();

COMPOSITOR.cursor.configure({ theme: "Bibata-Modern-Classic", size: 24 });

COMPOSITOR.gpu.selectRender(
  (gpus) => gpus.find((gpu) => gpu.driver === "nvidia") ?? "auto",
);

COMPOSITOR.input.configure((input) => {
  input.global = {
    pointer: { pointerAccel: 0, accelProfile: "flat" },
    keyboard: {
      layout: "us",
      repeatRate: 40,
      repeatDelay: 300,
      numLock: "on",
    },
  };
});

const STREAM_OUTPUT = "sunshine";
const HOT_RELOAD_STREAM = "config.citrus-stream";

interface Stream {
  only: boolean;
  width: number;
  height: number;
}

let stream: Stream | null = null;

COMPOSITOR.onDisable((event) => {
  if (event.isReloading) {
    event.persist(HOT_RELOAD_STREAM, stream);
  }
});

COMPOSITOR.onEnable((event) => {
  if (event.isReloading) {
    stream = event.restore<Stream | null>(HOT_RELOAD_STREAM) ?? null;
    COMPOSITOR.output.reconfigure();
  }
});

COMPOSITOR.output.configure((context) => {
  const display: DisplayConfigDraft = {};
  const monitors = context.connected.filter(
    (output) => output.name !== STREAM_OUTPUT,
  );

  for (const output of monitors) {
    const main = output.model === "AW3926QW";
    display[output.name] = {
      mode: "extend",
      resolution: main
        ? { width: 5120, height: 2160, refreshRate: 165 }
        : "best",
      position: main ? { x: 0, y: 0 } : "auto",
      scale: 1,
      vrr: false,
    };
  }

  const overlaid = DISPLAY_SETTINGS.overlay(display, context.connected);
  if (!stream) {
    return overlaid;
  }

  if (stream.only) {
    for (const output of monitors) {
      overlaid[output.name] = { mode: "disabled" };
    }
    overlaid[STREAM_OUTPUT] = { mode: "extend", position: { x: 0, y: 0 }, scale: 1 };
    return overlaid;
  }

  const area = (output: (typeof monitors)[number]) =>
    output.resolution
      ? (output.resolution.width * output.resolution.height) / output.scale ** 2
      : 0;
  const [main] = monitors
    .filter((output) => output.enabled && output.resolution)
    .sort((a, b) => area(b) - area(a));
  overlaid[STREAM_OUTPUT] = {
    mode: "extend",
    position: main?.resolution
      ? {
          x:
            main.position.x +
            Math.floor((main.resolution.width / main.scale - stream.width) / 2),
          y: main.position.y + Math.floor(main.resolution.height / main.scale),
        }
      : "auto",
    scale: 1,
  };
  return overlaid;
});

WORKSPACE_IPC.handle("citrus.stream", (params) => {
  const request = params as Partial<Stream> | undefined;
  if (COMPOSITOR.output.get(STREAM_OUTPUT)) {
    COMPOSITOR.output.remove(STREAM_OUTPUT);
  }
  stream =
    request?.width && request.height
      ? {
          only: request.only === true,
          width: request.width,
          height: request.height,
        }
      : null;
  if (stream) {
    COMPOSITOR.output.create({
      name: STREAM_OUTPUT,
      width: stream.width,
      height: stream.height,
      scale: 1,
    });
  }
  COMPOSITOR.output.reconfigure();
  return stream;
});

function windowFrom(params: unknown) {
  const id = (params as { id?: string } | undefined)?.id;
  return id === undefined ? undefined : HYBRID_WINDOW_MANAGER.findWindowById(id);
}

WORKSPACE_IPC.handle("citrus.windows", () =>
  HYBRID_WINDOW_MANAGER.listWindows().map((window) => ({
    id: window.id,
    appId: window.appId.peek() ?? "",
    title: window.title.peek(),
    pid: window.pid ?? null,
    focused: window.isFocused.peek(),
    rect: window.position,
  })),
);
WORKSPACE_IPC.handle("citrus.focus", (params) => {
  const window = windowFrom(params);
  if (!window) {
    return false;
  }
  HYBRID_WINDOW_MANAGER.activateWindowById(window.id, { instant: true });
  scheduleWorkspaceBroadcast();
  return true;
});
WORKSPACE_IPC.handle("citrus.close", (params) => {
  const window = windowFrom(params);
  window?.close();
  return window !== undefined;
});
WORKSPACE_IPC.handle("citrus.pointer", (params) => {
  const { x, y } = params as { x: number; y: number };
  COMPOSITOR.cursor.setPosition({ x, y });
  return true;
});

COMPOSITOR.event.onFirstCommit((window) => {
  if (window.state[WINDOW_STATE_FULLSCREEN]()) {
    return;
  }
  const area = COMPOSITOR.layer.usableArea(
    HYBRID_WINDOW_MANAGER.getCurrentMonitorName(),
  );
  const workspace = HYBRID_WINDOW_MANAGER.getCurrentWorkspace();
  if (!area || !workspace || workspace.isTiled) {
    return;
  }
  let rect;
  if (
    window.appId.peek() === "zen-beta" &&
    /^(Picture-in-Picture|ピクチャーインピクチャー)$/.test(window.title.peek())
  ) {
    rect = {
      x: area.x + area.width - 984,
      y: area.y + area.height - 564,
      width: 960,
      height: 540,
    };
  } else if (window.appId.peek() === "steam_app_3681610") {
    rect = {
      x: area.x + (area.width - 1920) / 2,
      y: area.y + (area.height - 1080) / 2,
      width: 1920,
      height: 1080,
    };
  } else {
    return;
  }
  window.state[WINDOW_STATE_RECT].set(rect);
  workspace.syncFloatingWindowRect(window, rect);
});

function spawn(command: string) {
  COMPOSITOR.process.spawn({ command });
}

function unlessLumine2(command: string) {
  spawn(`systemctl --user -q is-active lumine2-client.service || { ${command}; }`);
}

const ANNOTATE = "satty -f - --copy-command wl-copy";

function captureFocusedWindow() {
  const window = HYBRID_WINDOW_MANAGER.listWindows().find((candidate) =>
    candidate.isFocused.peek(),
  );
  if (window) {
    const { x, y, width, height } = window.position;
    const geometry = [x, y, width, height].map(Math.round);
    unlessLumine2(
      `grim -g "${geometry[0]},${geometry[1]} ${geometry[2]}x${geometry[3]}" - | ${ANNOTATE}`,
    );
  }
}

const CAPTURE_REGION = `region=$(slurp -d) && grim -g "$region" - | ${ANNOTATE}`;
const captureScreen = () =>
  unlessLumine2(
    `grim -o "${HYBRID_WINDOW_MANAGER.getCurrentMonitorName()}" - | ${ANNOTATE}`,
  );

COMPOSITOR.key.bind("terminal-return", "Super+Return", () => spawn("kitty"));
COMPOSITOR.key.bind("chrome", "Super+B", () => spawn("zen-beta"));
COMPOSITOR.key.bind("bitwarden", "Super+Shift+B", () => spawn("bitwarden"));
COMPOSITOR.key.bind("discord", "Super+D", () => spawn("discord"));
COMPOSITOR.key.bind("dolphin", "Super+E", () => spawn("thunar"));
COMPOSITOR.key.bind("lumine2-stop", "Super+F12", () =>
  spawn('touch "$XDG_RUNTIME_DIR/lumine2-stop"'),
);

COMPOSITOR.key.bind("screenshot", "Super+P", () => spawn(CAPTURE_REGION));
COMPOSITOR.key.bind("screenshot-region", "Super+Shift+S", () => spawn(CAPTURE_REGION));
COMPOSITOR.key.bind("screenshot-freeze", "Super+Ctrl+P", captureScreen);
COMPOSITOR.key.bind("screenshot-screen", "Print", captureScreen);
COMPOSITOR.key.bind("screenshot-window", "Alt+Print", captureFocusedWindow);
COMPOSITOR.key.bind("screenshot-window-sysrq", "Alt+Sys_Req", captureFocusedWindow);

const HELD = { repeat: true, locked: true };
const brightness = (step: string) =>
  unlessLumine2(
    `flock -n "$XDG_RUNTIME_DIR/ddcutil.lock" ddcutil --noverify setvcp 10 ${step} 5`,
  );
COMPOSITOR.key.bind("brightness-down", "Alt+bracketleft", () => brightness("-"), HELD);
COMPOSITOR.key.bind("brightness-up", "Alt+bracketright", () => brightness("+"), HELD);

const volume = (change: string) =>
  spawn(`wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ ${change}`);
COMPOSITOR.key.bind("volume-down", "XF86AudioLowerVolume", () => volume("5%-"), HELD);
COMPOSITOR.key.bind("volume-up", "XF86AudioRaiseVolume", () => volume("5%+"), HELD);
COMPOSITOR.key.bind(
  "volume-mute",
  "XF86AudioMute",
  () => spawn("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),
  { locked: true },
);

for (let index = 1; index <= 10; index += 1) {
  COMPOSITOR.key.bind(`workspace-${index}`, `Super+${index % 10}`, () => {
    HYBRID_WINDOW_MANAGER.activate(
      HYBRID_WINDOW_MANAGER.getCurrentMonitorName(),
      index,
    );
    scheduleWorkspaceBroadcast();
  });
}

export default COMPOSITOR;
