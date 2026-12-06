export const poses = {
  idle: { asset: 'idle', label: '看山在旁边' },
  hello: { asset: 'hello', label: '醒来啦', duration: 4000 },
  eating: { asset: 'idle', label: '吃小鱼干', duration: 1400 },
  play: { asset: 'ball', label: '在玩球', duration: 4000 },
  sleep: { asset: 'sleep-curled', label: '蜷起来睡着了', symbol: 'Zzz' },
  drowsy: { asset: 'nap', label: '有点困', symbol: 'z', duration: 5000 },
  thinking: { asset: 'think-once', label: '正在想事情', symbol: '…', duration: 6000 },
  wander: { asset: 'wander', label: '到处看看', duration: 3000 },
};

export const initialPet = { pose: 'idle', snacks: 0, plays: 0, catches: 0, revision: 0, lastAction: null, expiresAt: null, sleepStartedAt: null, idleUntil: null, lastIdlePose: null };
export const sleepDuration = 2500;
const idleDelay = 30_000;
const automaticNapDuration = 35_000;
const idlePoses = ['hello', 'eating', 'play', 'drowsy', 'thinking', 'wander', 'sleep'];

const actions = new Map([
  ['feed', 'eating'], ['play', 'play'], ['sleep', 'sleep'], ['wake', 'hello'], ['think', 'thinking'], ['wander', 'wander'],
]);

export function petAction(state, action, now = Date.now()) {
  if (action !== 'catch' && !actions.has(action)) return null;
  const candidates = Object.keys(poses).filter(pose => pose !== state.pose && pose !== 'idle');
  const pose = action === 'catch' ? candidates[Math.floor(Math.random() * candidates.length)] : actions.get(action);
  const duration = poses[pose].duration;
  return {
    pose,
    snacks: state.snacks + Number(action === 'feed'),
    plays: state.plays + Number(action === 'play'),
    catches: state.catches + Number(action === 'catch'),
    revision: state.revision + 1,
    lastAction: action,
    expiresAt: duration ? now + duration : null,
    sleepStartedAt: pose === 'sleep' ? state.pose === 'sleep' ? state.sleepStartedAt : now : null,
    idleUntil: null,
    lastIdlePose: state.lastIdlePose ?? null,
  };
}

export function settlePet(state, now = Date.now()) {
  if (state.pose === 'sleep' && state.lastAction === 'auto') {
    const wakeAt = state.expiresAt ?? (state.sleepStartedAt ?? now) + automaticNapDuration;
    if (wakeAt <= now) {
      return { ...state, pose: 'hello', sleepStartedAt: null, expiresAt: now + poses.hello.duration, revision: state.revision + 1 };
    }
    return state.expiresAt === wakeAt ? state : { ...state, expiresAt: wakeAt };
  }
  if (state.expiresAt == null || state.expiresAt > now) return state;
  return { ...state, pose: 'idle', expiresAt: null, idleUntil: state.expiresAt + idleDelay, revision: state.revision + 1 };
}

export function advancePet(state, now = Date.now(), random = Math.random) {
  const current = settlePet(state, now);
  if (current.pose !== 'idle') return current;
  if (current.idleUntil == null) return { ...current, idleUntil: now + idleDelay };
  if (now < current.idleUntil) return current;
  const choices = idlePoses.filter(pose => pose !== current.lastIdlePose);
  const pose = choices[Math.floor(random() * choices.length)];
  const duration = pose === 'sleep' ? automaticNapDuration : poses[pose].duration;
  return {
    ...current, pose, lastAction: 'auto', lastIdlePose: pose,
    expiresAt: duration ? now + duration : null, sleepStartedAt: pose === 'sleep' ? now : null,
    idleUntil: null, revision: current.revision + 1,
  };
}

export function restorePet(state) {
  if (!state || !Object.hasOwn(poses, state.pose) ||
    !['snacks', 'plays', 'catches', 'revision'].every(key => Number.isSafeInteger(state[key]) && state[key] >= 0)) return initialPet;
  const now = Date.now();
  const pose = poses[state.pose];
  const expiresAt = pose.duration ? Math.min(now + pose.duration, Number.isFinite(state.expiresAt) ? state.expiresAt : now) : null;
  const { snacks, plays, catches, revision } = state;
  const lastAction = actions.has(state.lastAction) || ['catch', 'auto'].includes(state.lastAction) ? state.lastAction : null;
  const sleepStartedAt = state.pose === 'sleep' && Number.isFinite(state.sleepStartedAt) && state.sleepStartedAt <= now
    ? state.sleepStartedAt : null;
  const idleUntil = state.pose === 'idle' && Number.isFinite(state.idleUntil) ? Math.min(state.idleUntil, now + idleDelay) : null;
  const lastIdlePose = idlePoses.includes(state.lastIdlePose) ? state.lastIdlePose : null;
  return settlePet({ pose: state.pose, snacks, plays, catches, revision, lastAction, expiresAt, sleepStartedAt, idleUntil, lastIdlePose }, now);
}
