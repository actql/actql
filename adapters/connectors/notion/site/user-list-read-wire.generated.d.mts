// Generated from src/connectors/notion/user-list-request.json; edit that original asset.
export declare const notionUserListReadWire: string;
export declare const notionUserListOperation: "notion:users:list";
export declare const notionUserListRequest: Readonly<{
  read: Readonly<{method: 'GET'; path: string; pageSize: Readonly<{parameter: string; limit: number}>;
    versionHeader: Readonly<{name: string; value: string}>}>;
  pagination: Readonly<{kind: 'cursor'; items: readonly string[]; next: readonly string[]; parameter: string}>;
}>;
