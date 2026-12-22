//! `yfme` on the command line, and the Home device without a window.
use clap::Parser;

#[derive(Parser)]
#[command(
    name = "yfme",
    version,
    about = "Your fav me: one chat with yourself, on every device"
)]
struct Cli {}

fn main() {
    let _ = Cli::parse();
}
