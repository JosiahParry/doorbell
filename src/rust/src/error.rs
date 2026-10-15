#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error(transparent)]
    Io(#[from] std::io::Error),
    #[error(transparent)]
    R(#[from] extendr_api::Error),
    #[error(transparent)]
    Http(#[from] hyper::http::Error),
    #[error("invalid response: {0}")]
    Response(String),
    #[error("invalid static path: {0}")]
    StaticPath(String),
    #[error("{0}")]
    Server(String),
}

pub type Result<T> = std::result::Result<T, Error>;

impl From<Error> for extendr_api::Error {
    fn from(e: Error) -> Self {
        match e {
            Error::R(e) => e,
            other => extendr_api::Error::Other(other.to_string()),
        }
    }
}
