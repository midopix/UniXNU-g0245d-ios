// SPDX-License-Identifier: MIT
// Bounded, allocation-free diagnostic state. No hardware or trust decisions.
#ifndef SHENG_BOOT_PROGRESS_CORE_H
#define SHENG_BOOT_PROGRESS_CORE_H
#define BP_COLS 120
#define BP_LOGS 14
/* v483: 10, so one photograph can show ten step probes at once.  The four
   PC-sample rows that used to sit on rows 12-15 are blanked while this is >6
   (see BootProgress.c) -- they only ever read "PC 0s p0 0/0" on this board. */
#define BP_HISTORY 10
struct bp_history { unsigned seconds; char text[BP_COLS]; };
struct bp_core {
  unsigned seconds, activity_at, limit, stall, frozen, reason, continuous;
  unsigned log_row, log_col, log_lines, history_count, dropped;
  unsigned long long reads, verified, failures;
  char logs[BP_LOGS][BP_COLS];
  struct bp_history history[BP_HISTORY];
};
static void bp_copy(char *out, const char *in) {
  unsigned n = 0;
  while (n < BP_COLS-1 && in[n]) { out[n] = in[n]; ++n; }
  /* bsd_init_kprintf passes literals that end in "\n"; the renderer shows any
     non-printable byte as '?', which is why every stage line used to end in a
     question mark.  Trim it so the row reads as the stage name only. */
  while (n && (out[n-1] == '\n' || out[n-1] == '\r')) { --n; }
  out[n] = 0;
}
static void bp_stage(struct bp_core *s, const char *text, unsigned now) {
  /* g0245d v485: 原来这里 `if (s->frozen) return;` —— 一旦冻结，面板就再也
     收不到新 stage，变成一次性快照。stall 现在是 30s（不是早期版本以为的
     2~3s），所以它在当前照片里并没有触发；但"记录端会永久闭嘴"这件事本身
     就足以让判读失真，因此改成永远记录，新 stage 到达即视为有进展。 */
  s->frozen = 0;
  struct bp_history *h = &s->history[s->history_count++ % BP_HISTORY];
  h->seconds = now; bp_copy(h->text, text); s->activity_at = now;
}
static void bp_char(struct bp_core *s, char c) {
  /* g0245d v485: 同样不再因为 frozen 丢掉控制台字符，否则冻结后的内核消息
     永远看不到。 */
  if (c == '\r') return;
  if (c == '\t') c = ' ';
  if (c != '\n' && (c < 32 || c > 126)) return;
  if (c == '\n' || s->log_col == BP_COLS-1) {
    s->log_row = (s->log_row + 1) % BP_LOGS;
    s->log_col = 0; s->logs[s->log_row][0] = 0; ++s->log_lines;
    if (c == '\n') return;
  }
  s->logs[s->log_row][s->log_col++] = c;
  s->logs[s->log_row][s->log_col] = 0;
}
// Logs/IRQs alone are not useful progress. Repeated I/O is activity, not proof
// of forward progress. Diagnostic mode freezes at a bound; continuous boot
// mode reports the same deadline without suspending the OS or its recorder.
static unsigned bp_poll(struct bp_core *s, unsigned now,
                         unsigned long long reads, unsigned long long verified,
                         unsigned long long failures) {
  /* g0245d v485: 原来 `if (s->frozen) return s->reason;` 会让秒数停在冻结那一刻，
     面板再也无法证明"机器还活着"。现在照常更新 seconds/activity，frozen 只作为
     一次性的"曾经静默过"标记显示出来。 */
  s->seconds = now;
  if (reads != s->reads || verified != s->verified || failures != s->failures)
    s->activity_at = now;
  s->reads = reads; s->verified = verified; s->failures = failures;
  s->reason = 0;
  if (now >= s->limit) s->reason = 2; // observation deadline, not a boot verdict
  else if (now >= s->activity_at && now - s->activity_at >= s->stall) s->reason = 1;
  if (s->reason && !s->continuous) s->frozen = 1;
  return s->reason;
}
#endif
