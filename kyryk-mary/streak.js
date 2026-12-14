// The same local calendar dates drive both the launcher and the on-screen counter.
let streakTimer;
function syncSeries() {
  const now = new Date();
  const yesterday = new Date(now);
  yesterday.setDate(now.getDate() - 1);
  if (state.streak && state.lastDay && state.lastDay < dateKey(yesterday)) {
    state.streak = 0;
    persist();
    return;
  }
  const last = state.streak ? state.lastDay : '';
  const risk = last === dateKey(yesterday) && now.getHours() >= 20;
  const fire = $('statStreak').parentElement;
  fire.classList.toggle('atRisk', risk);
  fire.title = risk ? 'Заверши урок до полуночи, чтобы сохранить серию' : 'Дней подряд';
  $('statStreak').textContent = $('profileStreak').textContent = state.streak;
  document.querySelector('.avatar').style.backgroundImage = risk ? 'url(night.webp)' : '';
  try { window.StreakIcon?.update(last); } catch {}
  clearTimeout(streakTimer);
  const next = new Date(now);
  next.setHours(now.getHours() < 20 ? 20 : 24, 0, 0, 0);
  streakTimer = setTimeout(syncSeries, next - now + 250);
}
document.addEventListener('visibilitychange', () => { if (!document.hidden) syncSeries(); });
syncSeries();
