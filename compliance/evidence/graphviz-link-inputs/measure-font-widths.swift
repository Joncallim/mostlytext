import Foundation
import CoreText
import CoreGraphics

for path in CommandLine.arguments.dropFirst() {
    let url = URL(fileURLWithPath: path) as CFURL
    let provider = CGDataProvider(url: url)!
    let graphicsFont = CGFont(provider)!
    let units = graphicsFont.unitsPerEm
    let font = CTFontCreateWithGraphicsFont(graphicsFont, CGFloat(units), nil, nil)
    let characters = (32 ..< 127).map(UniChar.init)
    var glyphs = [CGGlyph](repeating: 0, count: characters.count)
    precondition(CTFontGetGlyphsForCharacters(font, characters, &glyphs, characters.count))
    var advances = [CGSize](repeating: .zero, count: glyphs.count)
    CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, &advances, glyphs.count)
    let widths = advances.map { Int($0.width.rounded()) }
    print(URL(fileURLWithPath: path).lastPathComponent,
          String(units), widths.map(String.init).joined(separator: ","))
}
