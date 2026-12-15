import { ChartLine, ClipboardCopy, ClipboardPaste, Copy, ListChecks, Settings } from 'lucide';
import type { IconNode } from 'lucide';
import { button, el, icon } from './dom';
import { reduced } from './sheet';

/**
 * First-run walkthrough. Steps are data so a sentence can change without a new screenshot.
 * The same three steps are in ios/Dossier/Sources/TutorialView.swift. Skip is on every page.
 * Reduce Motion shows the end state and does not travel.
 */
export interface TutorialStep {
  id: string;
  title: string;
  body: string;
  scene: 'log' | 'ghost' | 'bar';
}

export const TUTORIAL_STEPS: TutorialStep[] = [
  {
    id: 'log',
    title: 'Just type it',
    body: 'A date, the day, then one exercise a line.',
    scene: 'log',
  },
  {
    id: 'ghost',
    title: 'Return accepts',
    body: 'The faint text is your last session. Keep typing to ignore it.',
    scene: 'ghost',
  },
  {
    id: 'bar',
    title: 'The bar',
    body: 'Dashboard for the trend, Lint for a slip, Settings for the weight.',
    scene: 'bar',
  },
];

const TABS: { name: string; glyph: IconNode; marked: boolean }[] = [
  { name: 'Dashboard', glyph: ChartLine, marked: true },
  { name: 'Copy day', glyph: ClipboardCopy, marked: false },
  { name: 'Copy all', glyph: Copy, marked: false },
  { name: 'Paste', glyph: ClipboardPaste, marked: false },
  { name: 'Lint', glyph: ListChecks, marked: true },
  { name: 'Settings', glyph: Settings, marked: true },
];

export function showTutorial(onDone: () => void | Promise<void>): void {
  const root = el('div', 'tutorial');
  root.setAttribute('role', 'dialog');
  root.setAttribute('aria-modal', 'true');
  root.setAttribute('aria-labelledby', 'tutorial-title');

  let page = 0;
  let closed = false;

  const count = el('div', 'tutorial-count');
  const skip = button('tutorial-skip glass', 'skip-tutorial', 'Skip', finish);
  skip.setAttribute('aria-label', 'Skip');
  const head = el('div', 'tutorial-head');
  head.append(count, skip);

  const stage = el('div', 'tutorial-stage');
  const title = el('h1', 'tutorial-title');
  title.id = 'tutorial-title';
  const body = el('p', 'tutorial-body');
  const copy = el('div', 'tutorial-copy');
  copy.append(title, body);

  const dots = el('div', 'tutorial-dots');
  dots.setAttribute('aria-hidden', 'true');
  const dotNodes = TUTORIAL_STEPS.map(() => el('span', 'tutorial-dot'));
  dots.append(...dotNodes);

  const back = button('tutorial-back glass', 'tutorial-back', '', () => go(page - 1));
  back.setAttribute('aria-label', 'Back');
  back.append(el('span', 'tutorial-chevron', '‹'));
  const next = button('tutorial-next', 'tutorial-next', 'Next', () => {
    if (page === TUTORIAL_STEPS.length - 1) finish();
    else go(page + 1);
  });
  const actions = el('div', 'tutorial-actions');
  actions.append(back, next);

  root.append(head, stage, copy, dots, actions);
  document.body.append(root);

  const onKey = (e: KeyboardEvent) => {
    if (e.key === 'Escape') {
      e.preventDefault();
      finish();
    } else if (e.key === 'ArrowRight') {
      e.preventDefault();
      if (page === TUTORIAL_STEPS.length - 1) finish();
      else go(page + 1);
    } else if (e.key === 'ArrowLeft' && page > 0) {
      e.preventDefault();
      go(page - 1);
    }
  };
  document.addEventListener('keydown', onKey);

  async function finish() {
    if (closed) return;
    closed = true;
    document.removeEventListener('keydown', onKey);
    await onDone();
    root.remove();
  }

  function go(nextPage: number) {
    page = Math.max(0, Math.min(TUTORIAL_STEPS.length - 1, nextPage));
    render();
  }

  function render() {
    const step = TUTORIAL_STEPS[page];
    count.textContent = `${page + 1} of ${TUTORIAL_STEPS.length}`;
    title.textContent = step.title;
    body.textContent = step.body;
    next.textContent = page === TUTORIAL_STEPS.length - 1 ? 'Done' : 'Next';
    back.hidden = page === 0;
    dotNodes.forEach((dot, i) => dot.classList.toggle('is-on', i === page));
    stage.replaceChildren(draw(step));
    if (!reduced()) {
      stage.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 220, easing: 'linear' });
    }
    next.focus();
  }

  render();
}

function draw(step: TutorialStep): HTMLElement {
  const card = el('div', 'tutorial-card');
  if (step.scene === 'bar') {
    card.classList.add('is-bar');
    const bar = el('div', 'tutorial-bar glass');
    for (const tab of TABS) {
      const item = el('span', tab.marked ? 'tutorial-tab is-marked' : 'tutorial-tab');
      item.append(icon(tab.glyph, 20), el('span', 'tutorial-tab-label', tab.name));
      bar.append(item);
    }
    card.append(bar);
    return card;
  }
  card.append(line('11/23', 'tutorial-date'), line('Push', ''));
  const exercise = el('div', 'tutorial-line');
  exercise.append(el('span', '', 'Bench-225-5/'));
  if (step.scene === 'ghost') {
    const ghost = el('span', 'tutorial-ghost', '205-8/');
    if (!reduced()) ghost.classList.add('is-in');
    exercise.append(ghost);
  }
  card.append(exercise);
  if (step.scene === 'ghost') {
    const key = el('div', 'tutorial-return', 'return');
    card.append(key);
  }
  return card;
}

function line(text: string, className: string): HTMLElement {
  return el('div', className ? `tutorial-line ${className}` : 'tutorial-line', text);
}
