use super::build_curl_command;
use crate::domain::network::NetworkEntry;

#[test]
fn query_curl_preserves_method_headers_and_body() {
    let mut entry = NetworkEntry::new_http(
        1,
        "QUERY".into(),
        "https://api.example.com/search?page=2".into(),
        String::new(),
    );
    entry.request_headers = Some(r#"{"Content-Type":"application/json"}"#.into());
    entry.request_body = Some(r#"{"filter":"active"}"#.into());

    let curl = build_curl_command(&entry);

    assert!(curl.starts_with("curl -X QUERY 'https://api.example.com/search?page=2'"));
    assert!(curl.contains("-H 'Content-Type: application/json'"));
    assert!(curl.contains(r#"-d '{"filter":"active"}'"#));
}
