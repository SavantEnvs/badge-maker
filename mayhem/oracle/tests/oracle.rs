use badge_maker::error::Error;
use badge_maker::{BadgeBuilder, Style};

fn svg(label: &str, msg: &str, color: &str, style: &str) -> String {
    BadgeBuilder::new()
        .label(label)
        .message(msg)
        .color_parse(color)
        .style_parse(style)
        .build()
        .unwrap()
        .svg()
}

#[test]
fn contains_text_and_aria() {
    let s = svg("badge", "maker", "#33B5E5", "flat");
    assert!(s.starts_with("<svg"));
    assert!(s.contains(">badge<"));
    assert!(s.contains(">maker<"));
    assert!(s.contains("aria-label=\"badge: maker\""));
    assert!(s.contains("#33B5E5") || s.contains("#33b5e5"));
}

#[test]
fn named_color_resolves() {
    let s = svg("a", "b", "brightgreen", "flat");
    assert!(s.contains("#4c1"));
}

#[test]
fn styles_differ() {
    let flat = svg("a", "b", "red", "flat");
    let plastic = svg("a", "b", "red", "plastic");
    let square = svg("a", "b", "red", "flatsquare");
    assert!(flat.contains("rx=\"3\""));
    assert!(!square.contains("rx=\"3\""));
    assert!(plastic.contains("linearGradient"));
}

#[test]
fn xml_escaped() {
    let s = svg("a<b", "c&d", "red", "flat");
    assert!(s.contains("a&lt;b"));
    assert!(s.contains("c&amp;d"));
    assert!(!s.contains("a<b"));
}

#[test]
fn width_grows_with_text() {
    let short = svg("a", "b", "red", "flat");
    let long = svg("aaaaaaaaaaaaaaaa", "bbbbbbbbbbbbbbbb", "red", "flat");
    let w = |s: &str| -> usize {
        let i = s.find("width=\"").unwrap() + 7;
        s[i..].split('"').next().unwrap().parse().unwrap()
    };
    assert!(w(&long) > w(&short));
}

#[test]
fn errors() {
    assert!(matches!(BadgeBuilder::new().label("x").build(), Err(Error::MessageNotSet)));
    assert!(BadgeBuilder::new().message("m").style_parse("bogus").build().is_err());
    assert!(BadgeBuilder::new().message("m").color_parse("notacolor!!").build().is_err());
}

#[test]
fn style_api() {
    let b = BadgeBuilder::new().message("m").style(Style::Plastic).build().unwrap();
    assert_eq!(b.style(), Style::Plastic);
    assert_eq!(b.message(), "m");
}
