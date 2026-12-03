# Swift coding standards

How every line of Swift looks in a BuildUI app: naming, formatting, types, optionals, errors,
concurrency, tests. Follow it for every Swift file you create or change.

- [AGENT_GUIDE.md](AGENT_GUIDE.md), with its topic files in [agent-guide/](agent-guide), says how
  to *build* with BuildUI: updaters, commands, navigation, modules. This file says how the *code*
  looks. When the two seem to disagree, the guide wins: its rules keep the app correct.
- Built on Apple's [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/).
- BuildUI and its [example app](https://github.com/seconddiff/BuildUIExample) follow every rule
  here: when unsure, look at how they do it.

---

## 1. The basics

1. **No warnings.** The code compiles cleanly in Swift 6 language mode. A warning you truly cannot
   fix gets a comment saying why, on the line above it.
2. **No dead code.** No commented-out code, unused functions, template stubs or unused imports.
   Git keeps the history.
3. **Clarity at the call site beats brevity.** Code is read far more often than it is written.

---

## 2. Naming

| What | Style | Examples |
|---|---|---|
| Types, protocols, enums, actors | `UpperCamelCase` | `QuizList`, `QuizStore`, `SyncEvent` |
| Functions, properties, variables, parameters | `lowerCamelCase` | `secondsLeft`, `fetchQuizzes`, `add(title:questions:)` |
| Enum cases | `lowerCamelCase` | `case notStarted`, `case quiz(id: Int)` |
| Constants | `lowerCamelCase`, like any property | `static let secondsPerQuestion = 10` |
| Generic parameters | `UpperCamelCase`: one letter or a word | `T`, `Value`, `Route` |
| Files | The main type they declare | `QuizList.swift`, `QuizzesRoute.swift` |

- **Name things after what they are, not their type:** `quizzes`, not `quizArray`; `isSaving`, not
  `savingFlag`.
- **Booleans read as assertions:** `isLoading`, `canSave`, `hasQuestions`.
- **Argument labels make the call read as a phrase:** `binding(\.title, onChange: …)`,
  `navigate(to: .results)`, `fetchActivity(for: userID)`.
- **No abbreviations**, except the well-known ones: `ID`, `URL`, `API`, `UI`, `JSON`. Write them
  all-caps, or all-lowercase at the start of a name: `quizID`, `userID`, `url`.
- **No prefixes** (`QAQuizList`, `BUIRouter`): modules already namespace types.
- **Protocols name a role** (`Feature`, `Updater`, `DependencyKey`); `-able`/`-ing` only for a
  capability (`Sendable`, `Equatable`).
- **BuildUI names:**

  | What | Name it | Examples |
  |---|---|---|
  | Updater | The screen, as a noun | `QuizList`, `PlayQuiz` |
  | Its view | Updater + `View` | `QuizListView` |
  | User actions | What the user did: `…Tapped`, `…Changed` | `saveTapped`, `titleChanged(String)` |
  | Command results | What happened | `loaded([Quiz])`, `saved`, `loadFailed(String)` |
  | Navigation actions | The destination | `results(quizID:)`, `previousScreen` |
  | Dependency | What it is: `…API`, `…Client`, `…Store` | `QuizAPI`, `SyncStore` |
  | Server types and their mapper | The model + `DTO`, + `Mapper` | `NoteDTO`, `NoteMapper` |
  | Feature modules | The feature; `…Implementation` for its implementation | `Play`, `PlayImplementation` |
  | Feature entry point | Feature + `Feature` | `PlayFeature` |

---

## 3. Files and imports

- **One main type per file**, named after it. Small helper types that only it uses may share the
  file. An updater and its view share one file: the updater first, then the view, then `#Preview`.
- **Import only what the file uses.** `Foundation` when you need it, `SwiftUI` only in files with
  views, `BuildUI` where the file uses it.
- **Imports are alphabetical**, ignoring case; `@testable import` lines go last:

  ```swift
  import BuildUI
  import BuildUITesting
  import QuizKit
  import Testing
  @testable import PlayImplementation
  ```

---

## 4. Formatting

- **Indent with 4 spaces**, never tabs.
- **Lines aim for 100 characters, and never pass 120.** Wrap long calls and signatures one
  argument per line, with the closing parenthesis on its own line:

  ```swift
  // ✅
  return .merge(
      .cancel(id: "timer"),
      .navigate(to: .results(quizID: state.quizID, score: state.score, total: total))
  )

  // ❌ 128 characters
  return .merge(.cancel(id: "timer"), .navigate(to: .results(quizID: state.quizID, score: state.score, total: total)))
  ```

- **Opening braces on the same line**; `else` on the line of the closing brace: `} else {`.
- **One blank line** between declarations, never two. No blank line right after `{` or before `}`.
- **Spaces:** around binary operators (`a + b`), after commas and colons, none before colons
  (`count: Int`, `["key": value]`), one after `//`.
- **Multi-line collection literals end with a trailing comma**, so adding an item touches one line:

  ```swift
  let settings: [SwiftSetting] = [
      .defaultIsolation(MainActor.self),
      .enableUpcomingFeature("InferIsolatedConformances"),
  ]
  ```

- **Every file ends with one newline**, and no line has trailing spaces.
- **No parentheses around conditions:** `if isSaving {`, not `if (isSaving) {`.

---

## 5. Comments and documentation

- **Comment why, not what.** The code says what it does; a comment says why it does it that way, or
  what is not obvious:

  ```swift
  // ✅
  .navigationBarBackButtonHidden(model.isSaving)   // leaving mid-save would strand the sheet

  // ❌
  .navigationBarBackButtonHidden(model.isSaving)   // hide the back button when saving
  ```

- **Describe what the code is now, never how it got there.** No "used to", "no longer", "was
  changed to". The commit message is the place for history.
- **Every public type and function has a `///` doc comment**: at least one sentence saying what it
  is or does. So does every public property whose meaning is not obvious from its name and type
  (`correctAnswer: Int` needs to say it is an index; `title: String` does not). Dependency values
  (`liveValue`, `testValue`) and plain initialisers don't need one.
- **Doc comments use Markdown**, with code in backticks and a short example when it helps:

  ```swift
  /// Saves a new quiz, and tells every screen.
  ///
  /// The server gives the quiz its ID, so two saves never get the same one.
  public func add(title: String, questions: [Question]) async throws -> Quiz
  ```

- **`// MARK: -` (with the hyphen)** divides a long file or type into sections:
  `// MARK: - Sheets and full-screen covers`.
- **No `TODO`/`FIXME` without a link** to the issue that tracks it: `// TODO: #42 …`.
- No block comments (`/* */`) outside generated code.

---

## 6. Types

- **Model data with structs and enums**: value types, compared by value, safe to share across
  threads. Mark models `Sendable`, and, in a main-actor-by-default app, `nonisolated`:

  ```swift
  nonisolated struct Quiz: Identifiable, Equatable, Sendable {
      let id: Int
      var title: String
      var questions: [Question]
  }
  ```

- **Prefer `let`.** Make a property `var` only when something changes it. An updater's `State` is
  the exception by design: `update(_:with:)` changes it, so its properties are `var`, except the
  ones the screen is created with (`let quizID`).
- **Classes only for identity or shared mutable state**: stores, a `Router`. Always `final`.
- **An `enum` with no cases** groups related constants or functions:
  `private enum Layout { static let spacing = 16.0 }`.
- **Conformances go on the type's declaration**, unless an extension groups a protocol's members
  more clearly; then put `// MARK: - ProtocolName` above it. Never extend a type just to group
  members by access level.
- **Use `Int`**, not `Int32` or `UInt8`, unless a format or API needs the size.
- **Computed properties for derived values**, without `get {}` when read-only:
  `var canSave: Bool { !questions.isEmpty && !isSaving }`.

---

## 7. Optionals

- **Never force-unwrap (`!`) or force-try (`try!`) in app or library code.** Unwrap with
  `guard let`, `if let`, optional chaining or `??`, and decide what happens when there is nothing:

  ```swift
  // ✅
  guard let question = state.question else {
      return .navigate(to: .previousScreen)
  }

  // ❌
  let question = state.question!
  ```

- **In tests, unwrap with `try #require(…)`**, which fails the test with a message instead of
  crashing the test run: `let sheet = try #require(router.presented).router`.
- **Bind with the same name:** `if let subtitle {`, `guard let self else { return }`.
- **No implicitly unwrapped optionals** (`var name: String!`).
- **Don't initialise optionals to `nil`:** `var errorMessage: String?`, not `= nil`.
- **`guard` for early exits**, so the main path is not nested: check, leave, then do the work.

---

## 8. Type inference and shorthand

- **Let the compiler infer types** you would otherwise repeat: `let message = "Hi"`, not
  `let message: String = "Hi"`. Annotate when the type isn't clear from the value, and for empty
  collections: `var quizzes: [Quiz] = []`, not `[Quiz]()`.
- **Use implicit member expressions** when the type is known: `.none`, `.sheet`,
  `.navigate(to: .previousScreen)`, `initialState: .init(quizID: 1)`.
- **Never write `Type.init(…)`**: write `Type(…)`. A bare `.init(…)` is fine where the type comes
  from the context, as in `initialState: .init(…)`.
- **Shorthand type names:** `[String]`, `[String: Int]`, `String?`, not `Array<String>`,
  `Dictionary<String, Int>`, `Optional<String>`.
- **Omit `self`** unless the compiler requires it.
- **Omit `return`** in single-expression functions, properties and closures.

---

## 9. Functions and closures

- **`Void`** for "returns nothing": `() -> Void`, not `() -> ()`.
- **Name unused closure parameters `_`:** `{ _ in }`.
- **Trailing closure syntax** for a final closure argument; label every closure when a call takes
  several, except the trailing one:

  ```swift
  FeatureStack(PlayFeature(), root: .quiz(id: 1)) { exit in
      print(exit)
  } withDependencies: {
      $0[QuizStore.self] = .previewWithSamples
  }
  ```

- **No `typealias` for function types.** Write the signature where it is used, so callers see what
  it takes. A `typealias` is fine for a shorter name of a generic type (`ViewModelOf<U>`).
- **`$0`** only in short closures whose meaning is obvious, such as `{ $0.title = "Europe" }` or
  `withDependencies: { $0[QuizStore.self] = store }`; name the parameter otherwise.
- **No retain cycles.** A class that stores a closure capturing `self` captures it
  `[weak self]`, then `guard let self else { return }`. Updaters are structs and commands capture
  dependencies (`[api]`), so BuildUI code rarely needs this. Never `unowned`.

---

## 10. Access control

- **The default is `internal`.** Make something `private` when only its own type uses it.
- **`private`, not `fileprivate`**, unless another type in the file needs it.
- **`public` only across module boundaries**, and only what another module uses: in a feature's
  implementation module, its `Feature` and its live values. See
  [agent-guide/modules.md](agent-guide/modules.md).
- **Expose read-only state as `public private(set) var`**, never a public setter for state only
  the type should change.
- **The access level comes first**, after attributes: `@MainActor public static let …`,
  `private static let …`, not `static private let`.

---

## 11. Control flow

- **`for … in`** over index loops; `map`, `filter`, `compactMap` when they make the intent clearer
  than a loop.
- **`first(where:)`**, not `filter { … }.first`; `contains(where:)`, not `filter { … }.isEmpty`.
- **`switch` over long `if`/`else if` chains**, and over enums always: list every case rather than
  using `default`, so a new case is a compile error where it must be handled.
- **A ternary (`a ? b : c`) for one simple condition only.** Never nest them.

---

## 12. Errors

- **Functions that can fail `throw`.** Don't return `nil` or `false` to mean "failed" when the
  caller would want to know why.
- **Error types are named after what failed** and declared where they are thrown: an enum when
  there are several cases, a struct for one (`struct Offline: Error {}`):

  ```swift
  enum QuizError: Error {
      case notFound(id: Int)
      case offline
  }
  ```

- **Stores and APIs pass errors up; updaters turn them into state.** A command catches, and sends an
  action with what the screen should show:

  ```swift
  return .run { [quizStore] trigger in
      do {
          try await quizStore.load()
          await trigger(.loaded)
      } catch {
          await trigger(.loadFailed("Could not load quizzes."))
      }
  }
  ```

- **Cancellation is not failure.** Where cancelling is normal, such as a newer sync replacing an
  older one, catch it first: `catch is CancellationError { return }`. Commands need no such
  `catch`: once a command is cancelled, `trigger` does nothing.
- **`fatalError(…)` only for programmer errors** that must never happen in a correct app, and
  always with a message saying what is wrong and how to fix it.

---

## 13. Concurrency

- **Swift 6 language mode, strict concurrency.** Apps are main-actor by default, as new Xcode 26
  projects are; the app's own packages use the same settings
  ([agent-guide/modules.md](agent-guide/modules.md#layout)). A library others use, such as
  BuildUI, keeps Swift's default isolation, so it works in any app.
- **Data that crosses actors is `Sendable`**: models, dependency clients, events.
- **No `DispatchQueue` and no completion handlers** in new code: `async`/`await`.
- **No `Task { }` to fire off work from views or updaters.** Async work is a `Command`, so it is
  cancelled with its screen and tested with `TestViewModel`. In views, `.task` and `.refreshable`
  call `await model.triggerAndWait(…)`.
- **Mutable state shared across tasks** lives in an `actor`, or behind a lock in a `final class`
  marked `Sendable`, as `Shared` and `Broadcast` are.
- **Never `nonisolated(unsafe)` or `@unchecked Sendable`** to silence the compiler. Fix the design,
  or explain in a comment why it is safe.

---

## 14. SwiftUI

- **Views only show state and send actions.** No logic, no formatting rules worth testing, no
  async work in a view: those belong to the updater, where tests reach them.
- **Hold the view model as `@State var model`** (AGENT_GUIDE rule 2).
- **Keep `body` short.** Move a part with its own meaning into a small `private` view or a
  computed property returning `some View`.
- **Constants for sizes and spacing** that repeat or carry meaning, such as a design system's
  tokens. One-off values in a single view may stay literal.
- **Every screen has a `#Preview`.** Every feature has a `FeatureStack` preview.
- **User-visible text is written for users**: full sentences in messages ("Could not load
  quizzes."), no internal codes.

---

## 15. Tests

- **Swift Testing** (`import Testing`, `@Test`, `#expect`, `#require`), not XCTest, except UI tests,
  which need XCTest.
- **Test suites that use BuildUI are `@MainActor`.**
- **Test names say what should happen**, as a phrase: `savingAddsTheQuizToTheStore`,
  `aFailedSaveShowsAnError`. No `test` prefix, except in XCTest, which needs it.
- **One behaviour per test.** Arrange, act, check, with a blank line between them when the test is
  more than a few lines.
- **Unwrap with `try #require`**, never `!` (section 7).
- **No real waiting.** Control time with a dependency, such as a `Ticker` whose stream the test
  yields to. A short `Task.sleep` is allowed only to let something that should *not* happen have
  its chance, with a comment saying so.
- **Test the code you own.** A feature's tests check its updaters, stores and entry point, not
  BuildUI's `Router` behaviour.

---

## 16. Before you finish

- [ ] No warnings; no `!`, `try!` or `as!` in app or library code.
- [ ] Imports alphabetical, `@testable` last; no unused imports.
- [ ] No line over 120 characters; 4-space indents; trailing commas in multi-line literals.
- [ ] Every public type and function has a `///` doc comment.
- [ ] Comments say why, and describe the code as it is now.
- [ ] Models are `Sendable` structs or enums; classes are `final`.
- [ ] Enums are switched over exhaustively, without `default`.
- [ ] Errors are thrown, turned into state in the updater; cancellation is not reported as failure.
- [ ] No `Task { }`, `DispatchQueue` or `@unchecked Sendable` added.
- [ ] Every screen has a `#Preview`; every updater has tests.
