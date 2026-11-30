// SPDX-License-Identifier: MIT
#ifndef SHENG_BOOT_PROGRESS_DISPLAY_H
#define SHENG_BOOT_PROGRESS_DISPLAY_H
#include "Font.h"
static const uint64_t font[] = GLYPH_FONT;
struct bp_display {
  uintptr_t frame;
  unsigned bound, width, height, stride, scale;
  unsigned yield_requested;
  // v479: G0245D's firmware framebuffer is RGB888 (3 bytes/pixel, GRB byte
  // order) and the XNU console only produces upright text by applying a
  // 180-degree flip plus a horizontal XOFF.  A generic bind keeps depth=32
  // and flip=0, so this stays a no-op on every other device.
  unsigned depth, flip, xoff;
  char previous[48][BP_COLS];
  uint32_t colors[48][2];
};
// Keep the first rows clear of the panel cut-out: the reference phone (Mi 8 SE) has a notch over
// roughly the top 4% of the frame, and row 0 is drawn at y=0. The inset is derived from the frame
// height so it follows any panel geometry.
static unsigned bp_top_inset(const struct bp_display *d) {
  return d->height / 24;
}
// v479: one bounded pixel writer for both RGB888 and ARGB8888.  'flip'
// reproduces the console's 180-degree orientation correction (the panel's
// scanout is inverted on G0245D); 'xoff' is the same horizontal offset the
// console applies after mirroring.  All other platforms keep flip=0,xoff=0.
static void bp_px(struct bp_display *d, unsigned x, unsigned y, uint32_t c) {
  if (d->flip) {
    int fx = (int)d->width - 1 - (int)x - (int)d->xoff;
    if (fx < 0) fx += (int)d->width;
    x = (unsigned)fx;
    y = d->height - 1 - y;
  }
  if (x >= d->width || y >= d->height) return;
  uintptr_t at = d->frame + (uintptr_t)y*d->stride + (uintptr_t)x*(d->depth == 24 ? 3u : 4u);
  if (d->depth == 24) {
    // Framebuffer byte order is G,R,B (see g0245d_fb_band in arm_init.c).
    volatile unsigned char *p = (volatile unsigned char *)at;
    p[0] = (unsigned char)((c >> 8) & 0xff);   // G
    p[1] = (unsigned char)((c >> 16) & 0xff);  // R
    p[2] = (unsigned char)(c & 0xff);          // B
  } else {
    *(volatile uint32_t *)at = c;
  }
}
static void bp_clear(struct bp_display *d) {
  if (!d->bound) return;
  for(unsigned y=0;y<d->height;++y) {
    if (__atomic_load_n(&d->yield_requested,__ATOMIC_ACQUIRE)) return;
    for(unsigned x=0;x<d->width;++x) bp_px(d,x,y,0);
  }
}
// Draw one text row on a background colour. Only the character cells that differ from the row's previous text are
// stored, so a scrolling log or a changing counter costs the changed cells, not the whole 120-column row; a colour change
// repaints the row.
static void bp_line_bg(struct bp_display *d, unsigned row, const char *text, uint32_t color, uint32_t background) {
  if (__atomic_load_n(&d->yield_requested,__ATOMIC_ACQUIRE)) return;
  unsigned inset = bp_top_inset(d);
  if (!d->bound || row >= 48 || inset + (row+1)*14*d->scale >= d->height) return;
  unsigned cols = d->width / (6*d->scale);
  if (cols >= BP_COLS) cols = BP_COLS-1;
  // Cache is only an output optimization. All framebuffer stores are bounded
  // by the supplied existing mapping's geometry, including padded rows.
  int recolor = d->colors[row][0] != color || d->colors[row][1] != background;
  if (!recolor && !strcmp(d->previous[row], text)) return;
  char old[BP_COLS];
  bp_copy(old, d->previous[row]);
  bp_copy(d->previous[row], text);
  d->colors[row][0] = color; d->colors[row][1] = background;
  unsigned len = (unsigned)strlen(text), old_len = (unsigned)strlen(old);
  for (unsigned x = 0; x < cols; ++x) {
    unsigned c = x < len ? (unsigned char)text[x] : ' ';
    unsigned was = x < old_len ? (unsigned char)old[x] : ' ';
    if (!recolor && c == was) continue;
    if (c < 32 || c > 126) c = '?';
    uint64_t glyph = font[c-32];
    for (unsigned y = 0; y < 14; ++y) {
      // Font.h stores the first six rows in the high word.
      unsigned bits = y < 6 ? (unsigned)(glyph >> (32+y*5)) :
                      y < 12 ? (unsigned)(glyph >> ((y-6)*5)) : 0;
      for (unsigned dx = 0; dx < 6; ++dx)
        for (unsigned sy = 0; sy < d->scale; ++sy)
          for (unsigned sx = 0; sx < d->scale; ++sx) {
            bp_px(d, x*6*d->scale+dx*d->scale+sx,
                     inset+row*14*d->scale+y*d->scale+sy,
                     dx < 5 && ((bits >> dx)&1) ? color : background);
          }
    }
  }
}
static void bp_line(struct bp_display *d, unsigned row, const char *text, uint32_t color) {
  bp_line_bg(d, row, text, color, 0);
}
#endif
