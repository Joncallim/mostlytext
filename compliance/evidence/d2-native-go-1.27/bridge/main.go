package main

/*
#include <stdlib.h>
*/
import "C"

import (
	"context"
	"fmt"
	"oss.terrastruct.com/d2/d2graph"
	"oss.terrastruct.com/d2/d2layouts/d2dagrelayout"
	"oss.terrastruct.com/d2/d2layouts/d2elklayout"
	"oss.terrastruct.com/d2/d2lib"
	"oss.terrastruct.com/d2/d2renderers/d2svg"
	"oss.terrastruct.com/d2/lib/log"
	"oss.terrastruct.com/d2/lib/memfs"
	"oss.terrastruct.com/d2/lib/textmeasure"
	"unsafe"
)

//export MostlyTextD2Render
func MostlyTextD2Render(input *C.char, inputLen C.int, output **C.char, outputLen *C.int) C.int {
	if input == nil || output == nil || outputLen == nil || inputLen <= 0 || inputLen > 65536 {
		return 2
	}
	*output = nil
	*outputLen = 0
	data := C.GoBytes(unsafe.Pointer(input), inputLen)
	fs, err := memfs.New(map[string]string{"index": string(data)})
	if err != nil {
		return 3
	}
	ruler, err := textmeasure.NewRuler()
	if err != nil {
		return 4
	}
	opts := &d2lib.CompileOptions{UTF16Pos: true, InputPath: "index", FS: fs, Ruler: ruler, LayoutResolver: func(engine string) (d2graph.LayoutGraph, error) {
		switch engine {
		case "dagre":
			return d2dagrelayout.DefaultLayout, nil
		case "elk":
			return d2elklayout.DefaultLayout, nil
		default:
			return nil, fmt.Errorf("unsupported layout")
		}
	}}
	renderOpts := &d2svg.RenderOpts{}
	diagram, _, err := d2lib.Compile(log.WithDefault(context.Background()), string(data), opts, renderOpts)
	if err != nil {
		return 5
	}
	board := diagram.GetBoard(nil)
	if board == nil {
		return 6
	}
	board.Layers = nil
	board.Scenarios = nil
	board.Steps = nil
	rendered, err := d2svg.Render(board, renderOpts)
	if err != nil || len(rendered) > 2*1024*1024 {
		return 7
	}
	*output = (*C.char)(C.CBytes(rendered))
	*outputLen = C.int(len(rendered))
	return 0
}

func main() {}
