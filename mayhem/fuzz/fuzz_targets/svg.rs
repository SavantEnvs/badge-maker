#![no_main]
use arbitrary::Arbitrary;
use badge_maker::{BadgeBuilder, Style};
use libfuzzer_sys::fuzz_target;

#[derive(Arbitrary, Debug)]
pub struct SvgInputs {
    pub label: String,
    pub message: String,
    pub link: String,
    pub link_left: String,
    pub link_right: String,
    pub style: u8,
}

// Logo setters are deliberately not driven: any logo makes render_logo hit its
// debug_assert capacity check (src/render/renderers/logo.rs:65; RAW_STR_LEN 47 < 51
// literal bytes), which ends every run at once. See mayhem/known-findings/README.md.
// Free-text setters -> build -> render. Err from build() is a legitimate
// rejection (e.g. no message set), so it is not asserted on; Ok is rendered.
fuzz_target!(|input: SvgInputs| {
    let style = match input.style % 3 {
        0 => Style::Flat,
        1 => Style::Plastic,
        _ => Style::FlatSquare,
    };
    if let Ok(badge) = BadgeBuilder::new()
        .label(&input.label)
        .message(&input.message)
        .link(&input.link)
        .link_left(&input.link_left)
        .link_right(&input.link_right)
        .style(style)
        .build()
    {
        let _ = badge.svg();
    }
});
