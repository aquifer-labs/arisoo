# Native Swift Data Ecosystem in Arisoo

Arisoo keeps its core daemon binary lean (~2.5 MB, zero JVM, zero heavy ML framework linked by default) while exposing idiomatic Swift 6.4 APIs designed to interoperate seamlessly with Apple's and Apache's native Swift data ecosystem:

## 1. `ArisooSession` & Lazy `ArisooDataFrame` (`apache/spark-connect-swift` style)
`ArisooSession` mirrors Spark Connect Swift's actor-based `SparkSession.builder` over Arisoo's `QueryExecutor` protocol:

```swift
let session = try ArisooSession.builder
  .engine(engine)
  .catalog("lake")
  .build()

let summary = try await session.table("fin.transactions")
  .filter(col("amount") > 1000 && col("category").isNotNull)
  .groupBy("category")
  .agg(.sum("amount", alias: "total"), .count())
  .orderBy("total", descending: true)
  .limit(20)
  .collect()
```

Because `QueryExecutor` is a minimal protocol, the same fluent `ArisooDataFrame` can target local embedded DuckDB/DuckLake, Apache Iceberg catalogs, or a remote Spark cluster via a thin [`apache/spark-connect-swift`](https://github.com/apache/spark-connect-swift) adapter (`SparkSession.sql(...)`).

## 2. Typed Table Models & Predicates (`SwiftData` style)
Conform structs to `ArisooModel` (`Sendable & Decodable`) to decode query results into strongly typed Swift values:

```swift
struct DailySpend: ArisooModel {
  static let tableName = "mart.daily_spend"
  let day: String
  let total: Double
}

let rows = try await session.table(DailySpend.self)
  .filter(col("total") >= 500)
  .collect(as: DailySpend.self)
```

For macOS/iOS companion apps, SwiftData handles local UI state, saved SQL snippets, and offline metadata while Arisoo serves the authoritative DuckLake/Iceberg analytics plane over HTTP/MCP.

## 3. Zero-Copy Apple Silicon ML Bridge (`mlx-swift`)
`ArisooDataFrame.toFloatMatrix(columns:)` materializes numeric features into a row-major `ContiguousArray<Float>` (`ColumnarFloatMatrix`) with `withUnsafeBufferPointer`, keeping `mlx-swift` optional so core servers remain tiny and portable:

```swift
import MLX

let matrix = try await session.table("mart.health__daily_features")
  .toFloatMatrix(columns: ["sleep_score", "hrv", "resting_hr"])

let tensor = matrix.withUnsafeBufferPointer { buffer in
  MLXArray(Array(buffer), [matrix.rowCount, matrix.columnCount])
}
```

## 4. Modern Swift 6.4 Features Used in Arisoo
- Strict concurrency (`swiftLanguageModes: [.v6]`), `actor`-isolated pools/sessions/ledgers, `Sendable` models.
- Typed throws (`throws(ArisooError)`) on `ArisooDataFrame.buildSQL()` and `ArisooSession.Builder.build()`.
- `Synchronization.Mutex` for zero-actor-hop synchronization in `PolyglotRunner`.
- Result builders (`@DAGBuilder` in `ArisooDAG`) for declarative polyglot pipelines mixing Swift, SQL, Python, Rust, and Java.
- `ContiguousArray<Float>` row-major buffers ready for `Accelerate.vDSP` and `mlx-swift`.

## 5. Apache Arrow Columnar Interchange (`apache/arrow-swift`)
Arisoo ships a zero-dependency Arrow C Data Interface compatible layer (`ArisooColumnarBatch` / `ArisooArrowField` / `ArisooColumnBuffer`) directly in `ArisooCore`:
- Exact Arrow format strings (`"l"`, `"g"`, `"b"`, `"u"`, `"tdD"`, `"tsu:UTC"`, `"n"`).
- LSB-first validity bitmaps, exact `nullCount`, and packed UTF-8 `offsets` + `bytes` buffers.
- Returned directly via `table.toColumnarBatch()` or `session.table(...).collectColumnar()`.

For applications linking [`apache/arrow-swift`](https://github.com/apache/arrow-swift), those contiguous buffers map cleanly onto `ArrowArray` / `RecordBatch` / `ArrowSchema` for zero-copy interchange across DuckDB, `apache/spark-connect-swift`, Python/PyArrow, and `mlx-swift`.
