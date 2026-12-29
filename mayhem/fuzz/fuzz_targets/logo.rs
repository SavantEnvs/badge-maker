#![no_main]
use arbitrary::Arbitrary;
use badge_maker::color::Color;
use badge_maker::{BadgeBuilder, Logo};
use libfuzzer_sys::fuzz_target;

// The logo surface: both Logo variants (image URL, inline SVG with an optional fill colour),
// rendered through the public builder. width/padding are u16/i16 so the whole range of a
// realistic logo size is explored. Wider values (6+ digit widths) trip the capacity
// debug_assert in render_logo (src/render/renderers/logo.rs:65), an upstream bug documented in
// mayhem/known-findings/README.md; the type bounds the domain, nothing is filtered or skipped.
#[derive(Arbitrary, Debug)]
pub struct LogoInputs {
    pub message: String,
    pub svg_logo: bool,
    pub text: String,
    pub color: Option<(u8, u8, u8)>,
    pub width: u16,
    pub padding: i16,
}

fuzz_target!(|input: LogoInputs| {
    let logo = if input.svg_logo {
        Logo::SVGLogo {
            svg: input.text,
            color: input.color.map(|(r, g, b)| Color::Rgb(r, g, b)),
            width: input.width as usize,
            padding: input.padding as isize,
        }
    } else {
        Logo::LogoImage {
            url: input.text,
            width: input.width as usize,
            padding: input.padding as isize,
        }
    };
    if let Ok(badge) = BadgeBuilder::new()
        .message(&input.message)
        .logo(logo)
        .build()
    {
        let _ = badge.svg();
    }
});
