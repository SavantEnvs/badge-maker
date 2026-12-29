#![no_main]
use arbitrary::Arbitrary;
use badge_maker::BadgeBuilder;
use libfuzzer_sys::fuzz_target;

#[derive(Arbitrary, Debug)]
pub struct ParseInputs {
    pub color: String,
    pub label_color: String,
    pub style: String,
}

// The string-parsing setters (color, label color, style), then render on Ok.
fuzz_target!(|input: ParseInputs| {
    if let Ok(badge) = BadgeBuilder::new()
        .label("label")
        .message("message")
        .color_parse(&input.color)
        .label_color_parse(&input.label_color)
        .style_parse(&input.style)
        .build()
    {
        let _ = badge.svg();
    }
});
