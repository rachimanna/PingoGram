// The newest build. The installers need its whole address.
const FILE = 'https://github.com/pingogram/pingogram.github.io/releases/latest/download/PingoGram.ipa';
for (const a of document.querySelectorAll('[data-way]')) a.href = a.dataset.way + FILE;

// Voices: one plays at a time, a second press stops it.
let sound = null, playing = null;
function stop() {
  if (!playing) return;
  sound.pause(); playing.setAttribute('aria-pressed', 'false');
  playing.lastElementChild.className = 'voice__dot'; playing.lastElementChild.innerHTML = '';
  playing = null;
}
for (const b of document.querySelectorAll('.voice')) b.onclick = () => {
  const same = b === playing;
  stop();
  if (same) return;
  playing = b; b.setAttribute('aria-pressed', 'true');
  b.lastElementChild.className = 'eq'; b.lastElementChild.innerHTML = '<i></i><i></i><i></i>';
  const now = sound = new Audio(`voice/pingo-voice-${b.dataset.voice}.mp3`);
  now.onended = () => now === sound && stop();
  now.play().catch(() => now === sound && stop());
};
