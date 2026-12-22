//! Prints what the engine sees at a link (for checking sites by hand).
#![allow(clippy::unwrap_used, clippy::expect_used)]
#[tokio::main]
async fn main() {
    let url = std::env::args().nth(1).expect("url");
    match yfme_saver::core::scan::probe(&url).await {
        Ok(p) => println!(
            "{:?} status={} title={:?} media={} images={} files={} thumb={:?}",
            p.kind,
            p.status,
            p.title,
            p.media.len(),
            p.images.len(),
            p.files.len(),
            p.thumbnail
        ),
        Err(e) => println!("error: {e:#}"),
    }
}
