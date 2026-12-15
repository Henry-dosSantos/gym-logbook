import '@fontsource/ibm-plex-mono/latin-400.css';
import '@fontsource/ibm-plex-mono/latin-600.css';
import './styles.css';
import { DEFAULT_SETTINGS } from './core/settings';
import type { Settings } from './core/types';
import { createEditor, scrollCaretIntoView, setSettings } from './editor';
import { parsedField } from './editor/state';
import { platform } from './platform';
import { createBar } from './ui/bar';
import { installTapFlash } from './ui/flash';
import { playIntro } from './ui/intro';
import { showTutorial as openTutorial } from './ui/tutorial';
import { createStrip } from './ui/strip';
import { hideBarBeforeKeyboard, trackViewport } from './viewport';

const SAVE_DELAY = 300;

function debounced(save: () => void): { schedule(): void; flush(): void; pending(): boolean } {
  let timer: number | undefined;
  return {
    schedule() {
      window.clearTimeout(timer);
      timer = window.setTimeout(() => {
        timer = undefined;
        save();
      }, SAVE_DELAY);
    },
    flush() {
      if (timer === undefined) return;
      window.clearTimeout(timer);
      timer = undefined;
      save();
    },
    pending: () => timer !== undefined,
  };
}

async function boot(): Promise<void> {
  const intro = playIntro();
  platform.start();

  const text = (await platform.load<string>('text').catch(() => undefined)) ?? '';
  let settings = (await platform.load<Settings>('settings').catch(() => undefined)) ?? DEFAULT_SETTINGS;

  const app = document.getElementById('app')!;
  const editorHost = document.createElement('div');
  editorHost.className = 'editor';

  const textSaver = debounced(() => void platform.save('text', view.state.doc.toString()).catch(() => undefined));
  const settingsSaver = debounced(() => void platform.save('settings', settings).catch(() => undefined));

  const toolbar = createStrip(() => requestAnimationFrame(() => scrollCaretIntoView(view)));
  const view = createEditor({
    parent: editorHost,
    text,
    settings,
    onChange: () => {
      textSaver.schedule();
      bar.setFlagCount(view.state.field(parsedField).flags.length);
    },
    onSuggestion: s => toolbar.setStrip(s.strip),
    onAccept: () => platform.haptic(),
    onFocus: focused => toolbar.setActive(focused),
  });

  const bar = createBar({
    view,
    getSettings: () => settings,
    updateSettings(next) {
      settings = next;
      view.dispatch({ effects: setSettings.of(next) });
      settingsSaver.schedule();
    },
    flushText() {
      void platform.save('text', view.state.doc.toString()).catch(() => undefined);
    },
    flushSettings: settingsSaver.flush,
    showTutorial() {
      openTutorial(async () => {
        await platform.save('tutorialSeen', true).catch(() => undefined);
      });
    },
  });

  bar.setFlagCount(view.state.field(parsedField).flags.length);
  app.append(editorHost, toolbar.el, bar.el);
  installTapFlash(app, editorHost, view);
  hideBarBeforeKeyboard(app, editorHost);
  trackViewport(app, () => {
    if (view.hasFocus) requestAnimationFrame(() => scrollCaretIntoView(view));
  });

  const seenPromise = platform.load<boolean>('tutorialSeen').catch(() => undefined);
  const skipTutorial = new URLSearchParams(location.search).get('tutorial') === 'skip';
  // Focus now, as before, so the log is ready while the mark is still on screen. The tutorial,
  // which appears after the mark, takes focus back until it is closed.
  view.focus();
  void intro.then(async () => {
    if (skipTutorial || (await seenPromise) === true) return;
    (document.activeElement as HTMLElement | null)?.blur();
    openTutorial(async () => {
      view.focus();
      await platform.save('tutorialSeen', true).catch(() => undefined);
    });
  });

  const flushAll = () => {
    textSaver.flush();
    settingsSaver.flush();
  };
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'hidden') flushAll();
  });
  window.addEventListener('pagehide', flushAll);
}

void boot();
