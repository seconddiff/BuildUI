# BuildUI: Data layer

Part of the [BuildUI agent guide](../AGENT_GUIDE.md). Read that file first: its rules and
architecture apply here too.

The data layer reaches the outside world, such as a server, files or a database, and gives the
rest of the app domain models. It has four parts, all `nonisolated` in a main-actor-by-default
app:

| Part | Does | Never |
|---|---|---|
| **API client** (`NotesAPI`) | One per area of data. Fetches, saves and deletes, maps DTOs to models, translates errors. May cache simply (a fixed expiry, cleared on its own writes) | calls a store, sends events, holds business rules, combines other API clients |
| **DTO** (`NoteDTO`) | The server's JSON, as the server sends it: its names, strings for dates and enums, optionals where the server may leave a field out | leaves the data layer |
| **Mapper** (`NoteMapper`) | Turns DTOs into domain models and back; throws when the data makes no sense | sends requests |
| **`Server`** | Builds requests for the app's backend, sends them, checks status codes, decodes JSON | knows any domain model |

The example app does all of this, with tests: `Server` in its
[`Networking`](https://github.com/seconddiff/BuildUIExample/tree/main/Modules/Networking) package, and the quiz API client, DTOs and mapper in
[`QuizKitImplementation/Data`](https://github.com/seconddiff/BuildUIExample/tree/main/Modules/QuizKitImplementation/Sources/QuizKitImplementation/Data).

No server yet? Write the whole data layer anyway, and give `Server` a `send` that answers in JSON,
from a separate package such as the example's [`PretendBackend`](https://github.com/seconddiff/BuildUIExample/tree/main/Modules/PretendBackend). It shares
no types with the app, so when the real server arrives, only `send` and that package go.

Name API clients after the data (`NotesAPI.fetchNotes`), never after endpoints
(`getNotesV2List`). A DTO belongs to one source: a second server gets its own DTOs.

## API client

```swift
nonisolated enum NotesAPIError: Error {
    case invalidData
}

extension NotesAPI {
    /// Notes on the app's server.
    static func live(server: Server) -> NotesAPI {
        NotesAPI(
            fetchNotes: {
                let dtos: [NoteDTO] = try await server.get("/notes")
                return try dtos.map(NoteMapper.note)
            },
            save: { id, text in
                try await server.put("/notes/\(id)", body: NoteMapper.dto(id: id, text: text))
            }
        )
    }
}
```

The `NotesAPI` type, with its `testValue` and `previewValue`, is the one in
[dependencies-and-stores](dependencies-and-stores.md#a-dependency). Stores
and updaters only ever call its closures.

## Server

One per backend, written once for the app. In a multi-module app it is its own `Networking`
module, with `public` types and a `public init` ([modules](modules.md#layout)):

```swift
import Foundation

nonisolated enum ServerError: Error {
    case offline
    case invalidRequest    // a path with `.` or `..` in it: refused, never sent
    case invalidResponse
    case status(Int)
}

/// The app's backend: builds requests, sends them, checks the answer and decodes it.
nonisolated struct Server: Sendable {
    let host: String
    var send: @Sendable (URLRequest) async throws -> (Data, URLResponse) = {
        try await URLSession.shared.data(for: $0)
    }

    static let production = Server(host: "api.example.com")

    /// Gets `path`, with `query` sent as encoded query items, and decodes the JSON answer.
    func get<Response: Decodable>(
        _ path: String,
        query: [String: String] = [:]
    ) async throws -> Response {
        let request = try request(path, method: "GET", query: query)
        return try JSONDecoder().decode(Response.self, from: try await data(for: request))
    }

    func put(_ path: String, body: some Encodable) async throws {
        var request = try request(path, method: "PUT")
        request.httpBody = try JSONEncoder().encode(body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        _ = try await data(for: request)
    }

    private func request(
        _ path: String,
        method: String,
        query: [String: String] = [:]
    ) throws -> URLRequest {
        // `..` would reach another endpoint: `/users/../admin` is `/admin` to the server.
        guard !path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }) else {
            throw ServerError.invalidRequest
        }
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = path
        if !query.isEmpty {
            components.queryItems = query.sorted { $0.key < $1.key }
                .map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else {
            throw ServerError.invalidRequest
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        return request
    }

    private func data(for request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await send(request)
        } catch let error as URLError where error.code == .notConnectedToInternet {
            throw ServerError.offline
        }
        guard let status = (response as? HTTPURLResponse)?.statusCode else {
            throw ServerError.invalidResponse
        }
        guard (200..<300).contains(status) else {
            throw ServerError.status(status)
        }
        return data
    }
}
```

Credentials, headers every request needs, and the decoder's settings go here, once. A second
backend is a second `Server`.

- **Never put text the user typed in a path.** `"/users/\(name)"` with the name `me/delete` calls
  `/users/me/delete`. Send it as a query item, `get("/users", query: ["name": name])`, or in the
  body. IDs the server gave you are fine in a path.
- **Never write a secret in the app**, such as an API key: anything in the app can be read out of
  it. Get a token from the server when the user signs in, keep it in the Keychain, and add it to
  each request here.

## DTOs and mappers

```swift
/// A note as the server sends it.
nonisolated struct NoteDTO: Codable, Sendable {
    let id: String        // the server sends IDs as strings
    let body: String?     // and leaves out empty notes' text
}

/// Converts between the server's notes and the app's.
nonisolated enum NoteMapper {
    static func note(from dto: NoteDTO) throws -> Note {
        guard let id = Int(dto.id) else {
            throw NotesAPIError.invalidData
        }
        return Note(id: id, text: dto.body ?? "")
    }

    static func dto(id: Int, text: String) -> NoteDTO {
        NoteDTO(id: String(id), body: text)
    }
}
```

- The mapper does the conversions: `String` to `Int`, `nil` to a default, date strings to `Date`,
  strings to enums. The domain model stays the way the app wants it.
- When one bad item should not lose the rest, skip it: `dtos.compactMap { try? NoteMapper.note(from: $0) }`.
- Errors: the `Server` throws `ServerError`, mappers throw the API client's own error
  (`NotesAPIError`). A store may wrap them in its own; the updater turns them into a message.

## Testing the data layer

- **Mappers:** decode sample JSON, the way the server sends it, then map:

  ```swift
  @Test func notesAreMappedFromTheServersJSON() throws {
      let json = Data(#"[{"id": "7", "body": "Milk"}, {"id": "8"}]"#.utf8)
      let dtos = try JSONDecoder().decode([NoteDTO].self, from: json)

      #expect(try dtos.map(NoteMapper.note) == [Note(id: 7, text: "Milk"), Note(id: 8, text: "")])
  }
  ```

- **API clients:** give `Server` a `send` that returns a canned answer, then call the API client:

  ```swift
  @Test func fetchingDecodesAndMapsTheServersNotes() async throws {
      let server = Server(host: "test", send: { _ in
          let response = try #require(
              HTTPURLResponse(url: URL(filePath: "/"), statusCode: 200, httpVersion: nil, headerFields: nil)
          )
          return (Data(#"[{"id": "7", "body": "Milk"}]"#.utf8), response)
      })

      #expect(try await NotesAPI.live(server: server).fetchNotes() == [Note(id: 7, text: "Milk")])
  }
  ```
- **Stores and updaters** never need the data layer: they get `NotesAPI(fetchNotes: { … })` with
  domain models, as in [dependencies-and-stores](dependencies-and-stores.md).
