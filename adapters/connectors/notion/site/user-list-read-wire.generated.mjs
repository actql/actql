// Generated from src/connectors/notion/user-list-request.json; edit that original asset.
export const notionUserListReadWire = "{\"method\":\"GET\",\"path\":\"/v1/users\",\"pageSize\":{\"parameter\":\"page_size\",\"limit\":100},\"versionHeader\":{\"name\":\"notion-version\",\"value\":\"2026-03-11\"}}";
export const notionUserListOperation = "notion:users:list";
export const notionUserListRequest = Object.freeze({
  read: Object.freeze({method: "GET", path: "/v1/users",
    pageSize: Object.freeze({"parameter":"page_size","limit":100}), versionHeader: Object.freeze({"name":"notion-version","value":"2026-03-11"})}),
  pagination: Object.freeze({kind: "cursor", items: Object.freeze(["results"]),
    next: Object.freeze(["next_cursor"]), parameter: "start_cursor"}),
});
