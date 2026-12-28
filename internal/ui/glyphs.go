package ui

import (
	"image/color"

	"fyne.io/fyne/v2"
	"fyne.io/fyne/v2/canvas"
	"fyne.io/fyne/v2/widget"
)

// glyphKind selects which status/disclosure mark a glyph draws.
type glyphKind int

const (
	glyphBehind       glyphKind = iota // down-arrow (commits to pull)
	glyphSynced                        // check (even with origin)
	glyphDirty                         // filled dot (uncommitted changes)
	glyphChevron                       // ▾ disclosure, group expanded
	glyphChevronRight                  // ▸ disclosure, group collapsed
	glyphError                         // "!" on a filled disc (fetch/status error)
)

// glyph is a tiny single-colour status/disclosure mark drawn from reusable
// canvas primitives rather than an SVG. Reusing one glyph widget per list row
// (mutated via Set) avoids allocating a new widget and registering a new
// renderer in Fyne's global renderer cache on every list refresh.
//
// Coordinates below are expressed in the design's 24×24 viewBox and scaled to the
// glyph's actual box in Layout, so the on-screen stroke width matches the mock
// (e.g. a stroke of 2 shown at a 15px box renders ~1.25px, exactly as the HTML).
type glyph struct {
	widget.BaseWidget
	kind   glyphKind
	col    color.Color
	box    float32 // width/height of the square glyph
	stroke float32 // stroke width in viewBox (24) units; 0 for the dot
}

func newGlyph(kind glyphKind, col color.Color, box, stroke float32) *glyph {
	g := &glyph{kind: kind, col: col, box: box, stroke: stroke}
	g.ExtendBaseWidget(g)
	return g
}

// Set updates the glyph's appearance in place without replacing the widget.
func (g *glyph) Set(kind glyphKind, col color.Color, box, stroke float32) {
	if g.kind == kind && g.col == col && g.box == box && g.stroke == stroke {
		return
	}
	g.kind, g.col, g.box, g.stroke = kind, col, box, stroke
	g.Refresh()
}

// segs returns the line segments (x1,y1,x2,y2) making up a stroked glyph, in
// 24×24 viewBox space. The dot glyph has none (it's a circle).
func (g *glyph) segs() [][4]float32 {
	switch g.kind {
	case glyphBehind:
		return [][4]float32{{12, 4, 12, 17}, {6, 11, 12, 17}, {12, 17, 18, 11}}
	case glyphSynced:
		return [][4]float32{{5, 13, 9, 17}, {9, 17, 19, 6}}
	case glyphChevron:
		return [][4]float32{{6, 9, 12, 15}, {12, 15, 18, 9}}
	case glyphChevronRight:
		return [][4]float32{{9, 6, 15, 12}, {15, 12, 9, 18}}
	default:
		return nil
	}
}

func (g *glyph) CreateRenderer() fyne.WidgetRenderer {
	disc := canvas.NewCircle(g.col)
	exDot := canvas.NewCircle(chipSelectedText)
	lines := [3]*canvas.Line{
		canvas.NewLine(g.col),
		canvas.NewLine(g.col),
		canvas.NewLine(g.col),
	}
	r := &glyphRenderer{
		g:       g,
		disc:    disc,
		exDot:   exDot,
		lines:   lines,
		objects: []fyne.CanvasObject{disc, lines[0], lines[1], lines[2], exDot},
	}
	r.syncObjects(g.Size())
	return r
}

type glyphRenderer struct {
	g       *glyph
	disc    *canvas.Circle  // dirty dot or error disc
	exDot   *canvas.Circle  // error exclamation dot
	lines   [3]*canvas.Line // stroked glyph segments or error stem (lines[0])
	objects []fyne.CanvasObject
}

func (r *glyphRenderer) MinSize() fyne.Size { return fyne.NewSize(r.g.box, r.g.box) }

// Layout draws the glyph at its intended box size, centred in whatever space it's
// given, scaled from the 24-unit viewBox — so a glyph placed in a taller/wider slot
// (e.g. the 18px status column) stays its true size rather than stretching to fill.
func (r *glyphRenderer) Layout(size fyne.Size) {
	r.syncObjects(size)
}

func (r *glyphRenderer) Refresh() {
	r.syncObjects(r.g.Size())
}

func (r *glyphRenderer) syncObjects(size fyne.Size) {
	side := r.g.box
	if size.Width > 0 && size.Height > 0 {
		if m := min(size.Width, size.Height); side > m {
			side = m
		}
	}
	offX := (size.Width - side) / 2
	offY := (size.Height - side) / 2
	scale := side / 24

	switch r.g.kind {
	case glyphDirty:
		r.disc.FillColor = r.g.col
		r.disc.Move(fyne.NewPos(offX, offY))
		r.disc.Resize(fyne.NewSize(side, side))
		r.disc.Show()
		r.disc.Refresh()
		r.exDot.Hide()
		for _, ln := range r.lines {
			ln.Hide()
		}
	case glyphError:
		r.disc.FillColor = r.g.col
		r.disc.Move(fyne.NewPos(offX, offY))
		r.disc.Resize(fyne.NewSize(side, side))
		r.disc.Show()
		r.disc.Refresh()

		stem := r.lines[0]
		stem.StrokeColor = chipSelectedText
		stem.Position1 = fyne.NewPos(offX+12*scale, offY+6.5*scale)
		stem.Position2 = fyne.NewPos(offX+12*scale, offY+13*scale)
		stem.StrokeWidth = r.g.stroke * scale
		stem.Show()
		stem.Refresh()
		r.lines[1].Hide()
		r.lines[2].Hide()

		dr := 1.5 * scale
		r.exDot.FillColor = chipSelectedText
		r.exDot.Move(fyne.NewPos(offX+12*scale-dr, offY+17*scale-dr))
		r.exDot.Resize(fyne.NewSize(2*dr, 2*dr))
		r.exDot.Show()
		r.exDot.Refresh()
	default:
		r.disc.Hide()
		r.exDot.Hide()
		segs := r.g.segs()
		for i, ln := range r.lines {
			if i >= len(segs) {
				ln.Hide()
				continue
			}
			pts := segs[i]
			ln.StrokeColor = r.g.col
			ln.Position1 = fyne.NewPos(offX+pts[0]*scale, offY+pts[1]*scale)
			ln.Position2 = fyne.NewPos(offX+pts[2]*scale, offY+pts[3]*scale)
			ln.StrokeWidth = r.g.stroke * scale
			ln.Show()
			ln.Refresh()
		}
	}
}

func (r *glyphRenderer) Objects() []fyne.CanvasObject { return r.objects }
func (r *glyphRenderer) Destroy()                     {}
