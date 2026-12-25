# Cmdlet reference

This document contains the full per-cmdlet reference for **PwshLocalFoundry**. See the main [README](../README.md) for installation, quick start, and other project-level information.

### `Get-FoundryVersion`

Returns the installed Foundry CLI version, or indicates SDK-only mode when the CLI is absent.
The result is cached for 60 minutes; use `-ByPassCache` to force a fresh lookup.

```powershell
Get-FoundryVersion

# Force a fresh lookup
Get-FoundryVersion -ByPassCache
```

| Parameter | Type | Required | Description |
|---|---|---|---|
| `ByPassCache` | `switch` | No | Skips the 60-minute in-memory cache and queries the CLI directly. |

The returned `PSCustomObject` has the following properties:

| Property | Description |
|---|---|
| `Source` | `'CLI'` when the Foundry CLI was found; `'SDK'` when only the .NET SDK is available. |
| `Version` | Semver string (e.g. `'0.10.0'`) parsed from CLI output, or `$null` in SDK mode. |
| `Message` | Raw CLI version string, or a descriptive SDK-mode message. |

The `Source` and `Version` properties drive the automatic API-path selection in `Invoke-FoundryApiRequest` (see [API endpoint changes (v0.10.0)](#api-endpoint-changes-v0100)).

---

### `Get-FoundryModelList`

Lists all models in the Foundry catalogue (downloaded or not).
Results are cached for 60 minutes; use `-ByPassCache` to force a fresh query.

When the Foundry CLI is installed, it calls `foundry model list --output json`.
When only the SDK is available (`Get-FoundryVersion` returns `Source = 'SDK'`), it compiles and runs a temporary .NET host that queries the catalogue via `Microsoft.AI.Foundry.Local`. The .NET 8 SDK is required in this case.

```powershell
Get-FoundryModelList

# Force a fresh catalogue query
Get-FoundryModelList -ByPassCache
```

| Parameter | Type | Required | Description |
|---|---|---|---|
| `ByPassCache` | `switch` | No | Skips the 60-minute in-memory cache and queries the source directly. |

Returns objects with the following properties:

| Property | Description |
|---|---|
| `alias` | Short model alias (e.g. `qwen2.5-0.5b`). |
| `id` | Full versioned model ID (e.g. `qwen2.5-0.5b-instruct-generic-cpu:4`). |
| `displayName` | Human-readable model name. |
| `type` | Model task: `Chat`, `Embedding`, `Multimodal`, or `Speech`. |
| `device` | Target hardware: `Cpu`, `Gpu`, or `Npu`. |
| `fileSizeMb` | Download size in megabytes. |
| `cached` | `$true` if the model is already downloaded locally. |
| `license` | License identifier (e.g. `MIT`). |
| `supportsToolCalling` | `$true` if the model supports tool/function calling. |

> **Note** — in SDK mode only CPU-compatible models are returned, because the SDK enumerates variants for the registered execution providers only. CLI mode returns all variants including NPU/GPU.

---

### `Get-FoundryModelCache`

Lists models that have already been downloaded to the local cache.

```powershell
Get-FoundryModelCache
```

---

### `New-FoundryMessage`

Creates a `FoundryMessage` object that holds the user prompt and an optional system prompt.

```powershell
# User prompt only — default system prompt is used
$msg = New-FoundryMessage -UserPrompt 'What is the capital of France?'

# With a custom system prompt
$msg = New-FoundryMessage -UserPrompt 'What is the capital of France?' `
                          -SystemPrompt 'You are a geography teacher.'
```

| Parameter | Type | Required | Description |
|---|---|---|---|
| `UserPrompt` | `string` | Yes | The user turn content. |
| `SystemPrompt` | `string` | No | Overrides the default system prompt (`You are a helpful assistant`). |

---

### `New-FoundryChatContext`

Creates a `FoundryChatContext` object for multi-turn conversations. It is seeded with a system prompt and an initial user prompt, then grows as the conversation continues — pass it to `New-FoundryChat -Context` instead of `-Message` to have each call automatically append the assistant's reply to the history.

```powershell
$ctx    = New-FoundryChatContext -UserPrompt 'Explain quantum computing in plain English'
$result = New-FoundryChat -Context $ctx -Model 'qwen2.5-0.5b-instruct-generic-cpu'
$result.message.content

# Continue the conversation — $ctx now includes the assistant's prior reply
$ctx.AddUserPrompt('Now explain it to a 5 year old')
$result2 = New-FoundryChat -Context $ctx -Model 'qwen2.5-0.5b-instruct-generic-cpu'
$result2.message.content
```

| Parameter | Type | Required | Description |
|---|---|---|---|
| `UserPrompt` | `string` | Yes | The initial user turn content. |
| `SystemPrompt` | `string` | No | Overrides the default system prompt (`You are a helpful assistant`). |

The object exposes the following methods:

| Method | Description |
|---|---|
| `AddUserPrompt([string])` | Appends a new user turn to the conversation. |
| `AddAssistantResponse([string])` | Appends an assistant turn to the conversation. Called automatically by `New-FoundryChat` after a successful `-Context` call. |
| `AddAssistantToolCalls([object])` | Appends an assistant turn requesting tool calls (`content = $null`, `tool_calls = ...`). Called automatically by `New-FoundryChat` when the model requests tools and `-Context` is used. |
| `AddToolResult([string] toolCallId, [string] content)` | Appends a tool result turn (`role = 'tool'`) for the given `tool_call_id`. Called automatically by `New-FoundryChat` after running a tool handler when `-Context` is used. |
| `GetMessages()` | Returns the full accumulated message history as an array of hashtables (`{role; content}`, plus `tool_calls` or `tool_call_id` on tool turns). |

---

### `New-FoundryTool`

Creates a `FoundryTool` object describing a function the model can call. Pass one or more to `New-FoundryChat -Tools` to enable function calling: when the model requests a tool, the handler is invoked with the model-provided arguments as named parameters, and the result is sent back to the model automatically.

```powershell
$tool = New-FoundryTool -Name 'Get-CurrentTime' `
    -Description 'Returns the current local date and time.' `
    -Handler { (Get-Date).ToString('o') }

$tool = New-FoundryTool -Name 'Get-VnetPeeringStatus' `
    -Description 'Returns the peering status of an Azure VNet' `
    -Parameters @{
        VnetName      = @{ type = 'string'; description = 'Name of the VNet' }
        ResourceGroup = @{ type = 'string'; description = 'Resource group of the VNet' }
    } `
    -Required 'VnetName', 'ResourceGroup' `
    -Handler { param($VnetName, $ResourceGroup) Get-VnetPeeringStatus @PSBoundParameters }
```

| Parameter | Type | Required | Default | Description |
|---|---|---|---|---|
| `Name` | `string` | Yes | — | The function name exposed to the model. |
| `Description` | `string` | Yes | — | Description used by the model to decide when to call the tool. |
| `Parameters` | `hashtable` | No | `@{}` | JSON-schema property definitions, keyed by parameter name. |
| `Required` | `string[]` | No | `@()` | Names of parameters the model must always provide. Each must exist as a key in `Parameters`. |
| `Handler` | `scriptblock` | Yes | — | Executed when the model calls the tool; model-provided arguments are splatted as named parameters. Exceptions are caught and returned to the model as an error string instead of throwing. |

The object exposes the following methods:

| Method | Description |
|---|---|
| `ToRequestObject()` | Returns the OpenAI-compatible `tools` array entry (`{type; function: {name; description; parameters}}`). Called automatically by `New-FoundryChat`. |
| `Invoke([hashtable])` | Runs `Handler` with the given arguments and returns a string result (non-string output is JSON-encoded). Never throws. |

---

### `Get-FoundryStatus`

Returns the status of the local Foundry OpenAI-compatible endpoint.

```powershell
Get-FoundryStatus
```

---

### `Start-FoundryWebServer`

Compiles and launches a minimal .NET host that uses the `Microsoft.AI.Foundry.Local` SDK to download execution providers, load a model, and expose an OpenAI-compatible HTTP endpoint as a background process.
Call `Stop-FoundryWebServer` to shut it down.

```powershell
$srv = Start-FoundryWebServer -ModelAlias 'qwen2.5-0.5b'
$srv.Endpoint   # e.g. "http://127.0.0.1:52495/v1"
$srv.ModelId
$srv.ProcessId
```

| Parameter | Type | Required | Default | Description |
|---|---|---|---|---|
| `ModelAlias` | `string` | Yes | — | Model alias or ID from the Foundry catalogue (e.g. `qwen2.5-0.5b`). |
| `Port` | `int` | No | `52495` | TCP port the web service will listen on. |
| `AppName` | `string` | No | `pwsh_foundry` | Application name forwarded to the SDK for telemetry. |
| `LogLevel` | `string` | No | `Warning` | SDK log verbosity: `Trace`, `Debug`, `Information`, `Warning`, `Error`, `Critical`, `None`. |
| `TimeoutSeconds` | `int` | No | `300` | Maximum seconds to wait for the server readiness signal. |

Returns a `PSCustomObject` with `Endpoint`, `ModelId`, `Port`, and `ProcessId`.

> **Requires the .NET 8 SDK** (`dotnet` on `PATH`). The cmdlet compiles a temporary C# host project using `Microsoft.AI.Foundry.Local.WinML` 1.2.0.

---

### `Stop-FoundryWebServer`

Terminates the background Foundry web server started by `Start-FoundryWebServer`, removes its temporary build directory, and clears module-level server state.

```powershell
Stop-FoundryWebServer
```

---

### `Save-FoundryModel`

Downloads a model into the local Foundry cache with `foundry model download`, and optionally loads it into the service.
The model must exist in the Foundry catalogue (`Get-FoundryModelList`) — a terminating error is thrown otherwise.
Models already cached are not downloaded again unless `-Force` is used. Supports `-WhatIf` and `-Confirm`.

> The Foundry Local service has no download endpoint, and `GET /models/load/{name}` refuses models that are not cached,
> so this cmdlet requires the Foundry CLI.

```powershell
Save-FoundryModel -ModelID 'phi-4-mini'

# Download (if needed) and load into the service
Save-FoundryModel -ModelID 'openai-whisper-small-generic-cpu:4' -Load
```

| Parameter | Type | Required | Default | Description |
|---|---|---|---|---|
| `ModelID` | `string` | Yes | — | Model alias (`whisper-small`), id or versioned id (`openai-whisper-small-generic-cpu:4`). |
| `Force` | `switch` | No | — | Re-downloads a cached model. A loaded model is unloaded for the download and loaded again afterwards. |
| `Load` | `switch` | No | — | Loads the model into the Foundry service after the download. |
| `Port` | `int` | No | — | Overrides the port used to reach the local Foundry service (with `-Load` / `-Force`). |

Returns an object with `Alias`, `Id`, `Downloaded` (`$false` when the model was already cached), `Loaded` and `Message`.

---

### `New-FoundryChat`

Sends a chat completion request to the local Foundry service and returns a mapped result object.

Since Foundry Local **0.10.0**, the service no longer auto-loads a model on the first request.
`New-FoundryChat` handles this automatically: it checks whether the requested model is loaded and calls the load endpoint if not. The first call for an unloaded model may take additional time while the model initialises.

Pass the bare model ID (without the `:version` suffix) — both forms are accepted.

Accepts either a single-turn `-Message` (from `New-FoundryMessage`) or a multi-turn `-Context` (from `New-FoundryChatContext`) — the two are mutually exclusive parameter sets.

```powershell
$msg    = New-FoundryMessage -UserPrompt 'Write a haiku about PowerShell'
$result = New-FoundryChat -Message $msg -Model 'qwen2.5-0.5b-instruct-generic-cpu'

$result.message.content   # assistant reply text
$result.model             # model that handled the request
$result.id                # completion ID
```

Multi-turn, using a `FoundryChatContext` (see [`New-FoundryChatContext`](#new-foundrychatcontext)):

```powershell
$ctx    = New-FoundryChatContext -UserPrompt 'Write a haiku about PowerShell'
$result = New-FoundryChat -Context $ctx -Model 'qwen2.5-0.5b-instruct-generic-cpu'

$ctx.AddUserPrompt('Now write one about Bash')
$result2 = New-FoundryChat -Context $ctx -Model 'qwen2.5-0.5b-instruct-generic-cpu'
```

Tool calling, using one or more `FoundryTool` objects (see [`New-FoundryTool`](#new-foundrytool)):

```powershell
$tool = New-FoundryTool -Name 'Get-CurrentTime' -Description 'Returns the current local time' `
    -Handler { (Get-Date).ToString('o') }

$ctx    = New-FoundryChatContext -UserPrompt 'What time is it right now?'
$result = New-FoundryChat -Context $ctx -Model 'Phi-4-mini-instruct-generic-gpu' -Tools $tool -ToolChoice 'Get-CurrentTime'

$result.message.content   # final answer, after the tool ran and its result was sent back to the model
```

> Small local models often don't emit structured tool calls from `-Tools` alone — force the first call with `-ToolChoice '<tool name>'` and let follow-up requests fall back to automatic (the module handles this for you).

| Parameter | Type | Required | Constraints | Description |
|---|---|---|---|---|
| `Message` | `FoundryMessage` | Yes (ParameterSet `Message`) | — | Message object from `New-FoundryMessage`. Mutually exclusive with `Context`. |
| `Context` | `FoundryChatContext` | Yes (ParameterSet `Context`) | — | Conversation object from `New-FoundryChatContext`. The assistant's reply is appended to it via `AddAssistantResponse` after a successful call, so the same object can be reused for the next turn. Mutually exclusive with `Message`. |
| `Model` | `string` | Yes | — | Model ID from `Get-FoundryModelList` (e.g. `qwen2.5-0.5b-instruct-generic-cpu`). The `:version` suffix is optional. |
| `Temperature` | `double` | No | 0.0 – 2.0 | Sampling temperature. |
| `MaxTokens` | `int` | No | 1 – 2048 | Maximum tokens to generate. |
| `TopP` | `double` | No | 0.0 – 1.0 | Nucleus sampling threshold. |
| `PresencePenalty` | `double` | No | -2.0 – 2.0 | Penalises tokens already present in the context. |
| `FrequencyPenalty` | `double` | No | -2.0 – 2.0 | Penalises tokens by their frequency in the context. |
| `User` | `string` | No | default: `pwshChat` | End-user identifier forwarded to the API. |
| `CountTokenOnly` | `switch` | No | — | Sends the same chat completion request but returns only the `usage` object (`prompt_tokens`, `completion_tokens`, `total_tokens`) instead of the full mapped result. No separate log entry is written in this mode. |
| `LogFilePath` | `string` | No | default: temp folder | Path to a log file. When the request completes, the system prompt, user prompt, and assistant response are appended to it as a JSON-line entry via `Add-FoundryLogEntry`. If omitted, entries are logged to `PwshLocalFoundry_ChatLog.jsonl` in the current user's temp directory. An invalid path (or one whose parent directory doesn't exist) throws a terminating error before any request is sent. Not applied when `-CountTokenOnly` is used. |
| `Tools` | `FoundryTool[]` | No | — | One or more tools (from `New-FoundryTool`) the model may call. When the model responds with tool calls, each handler is invoked and the results are sent back automatically until the model produces a final answer or `MaxToolRounds` is reached. |
| `ToolChoice` | `string` | No | — | `'auto'`, `'none'`, `'required'`, or the name of one of `Tools` to force that specific call on the first request. Follow-up requests after tool execution always revert to automatic. Requires `Tools`. |
| `MaxToolRounds` | `int` | No | 1 – 10, default `5` | Maximum number of tool-execution rounds before `Tools` is omitted from the request, forcing the model to answer. |

```powershell
# Get only the token usage for a request
$usage = New-FoundryChat -Message $msg -Model 'qwen2.5-0.5b-instruct-generic-cpu' -CountTokenOnly
$usage.prompt_tokens
$usage.completion_tokens
$usage.total_tokens
```

The returned `PSCustomObject` has the following properties:

| Property | Source |
|---|---|
| `id` | `$response.id` |
| `object` | `$response.object` |
| `model` | `$response.model` |
| `message` | `$response.choices[0].message` |
| `usage` | `$response.usage` — `{ prompt_tokens; completion_tokens; total_tokens }` |
| `successful` | `$response.successful` |
| `finish_reason` | `$response.choices[0].finish_reason` (e.g. `'stop'`, `'tool_calls'`, `'length'`) |

---

### `New-FoundryAudioTranscription`

Transcribes an audio file to text using a local Foundry Whisper model by calling `POST /v1/audio/transcriptions`.
The model is resolved against the catalog (alias, id or versioned id) and loaded automatically if needed.

> **Requires Foundry Local 0.11.0+.** The endpoint receives the absolute path of the audio file (not an upload), so the
> file must be readable by the local Foundry service. Requests are subject to the module's 120-second API timeout.

```powershell
New-FoundryAudioTranscription -ModelId 'whisper-small' -AudioFile 'C:\recordings\meeting.mp3'

# Object output, transcribed into French
New-FoundryAudioTranscription -ModelId 'whisper-large-v3-turbo' -AudioFile './interview.wav' `
                              -Language 'fr' -ResponseFormat 'json'
```

| Parameter | Type | Required | Default | Description |
|---|---|---|---|---|
| `ModelId` | `string` | Yes | — | Whisper model alias, id or versioned id (must match `whisper`, case-insensitive). |
| `AudioFile` | `string` | Yes | — | Path to the audio file. Must exist and have a `.mp3`, `.wav`, `.flac`, `.ogg`, or `.webm` extension. |
| `Language` | `string` | No | auto-detect | ISO-639-1 code. When it differs from the spoken language, Whisper translates into it. |
| `Prompt` | `string` | No | — | Text to guide the style or continue a previous segment. |
| `Temperature` | `double` | No | — | Sampling temperature between 0 and 1. |
| `ResponseFormat` | `string` | No | `text` | One of `text`, `json`. |
| `LogFilePath` | `string` | No | default: temp folder | Path to a log file. When the request completes, an entry is appended via `Add-FoundryLogEntry` recording the model, the audio file/language as the "user prompt", and the transcription result as the "assistant response". If omitted, entries are logged to `PwshLocalFoundry_ChatLog.jsonl` in the current user's temp directory. An invalid path throws a terminating error before any request is sent. |

Returns the transcribed text as a string when `-ResponseFormat text` (the default), or an object with `Id`, `Text`, `Model`, `AudioFile` and `Language` when `-ResponseFormat json`.
See [samples/audio-transcription.ps1](../samples/audio-transcription.ps1).

---

### `New-FoundryEmbedding`

Creates embedding vectors for one or more texts using a local Foundry embedding model (e.g. `qwen3-embedding-0.6b`, `qwen3-embedding-8b`), via the `/v1/embeddings` endpoint.

Embedding models don't support chat completions — use this cmdlet instead of `New-FoundryChat` for them. As with `New-FoundryChat`, the requested model is loaded automatically if it isn't already loaded.

`-Text` accepts an array or pipeline input; all texts are batched into a single API request and one result object is emitted per input.

```powershell
New-FoundryEmbedding -Model 'qwen3-embedding-0.6b' -Text 'PowerShell is a shell and scripting language'

# Batch multiple texts, including via the pipeline
$vectors = 'first document', 'second document' | New-FoundryEmbedding -Model 'qwen3-embedding-0.6b'
```

| Parameter | Type | Required | Description |
|---|---|---|---|
| `Text` | `string[]` | Yes | One or more texts to embed. Accepts pipeline input; piped strings are batched into a single request. |
| `Model` | `string` | Yes | ID of a local Foundry embedding model. The `:version` suffix is optional. |

The returned `PSCustomObject` (one per input text) has the following properties:

| Property | Description |
|---|---|
| `Index` | Zero-based position of the text within the batch. |
| `Text` | The input text this embedding corresponds to. |
| `Embedding` | The embedding vector as `double[]`. |
| `Model` | Model that produced the embedding. |
| `Usage` | Token usage object from the API response. |

---

### `Compare-FoundryEmbedding`

Computes the cosine similarity between two embedding vectors — no API call is made, this is pure math. Returns a `double` between `-1` (opposite) and `1` (identical direction); `0` means unrelated.

Accepts either raw `double[]` vectors or the objects emitted by `New-FoundryEmbedding` (the `Embedding` property is unwrapped automatically), so the two forms can be mixed.

```powershell
$a = New-FoundryEmbedding -Model 'qwen3-embedding-0.6b' -Text 'the cat sat on the mat'
$b = New-FoundryEmbedding -Model 'qwen3-embedding-0.6b' -Text 'a feline rested on the rug'

Compare-FoundryEmbedding -ReferenceEmbedding $a -DifferenceEmbedding $b
```

| Parameter | Type | Required | Description |
|---|---|---|---|
| `ReferenceEmbedding` | `object` | Yes | First embedding vector, or a `New-FoundryEmbedding` result object. |
| `DifferenceEmbedding` | `object` | Yes | Second embedding vector, or a `New-FoundryEmbedding` result object. |

Throws a terminating error (`FoundryEmbeddingLengthMismatch`) if the two vectors are empty or of different lengths.

> See [`samples/embedding-search.ps1`](../samples/embedding-search.ps1) for a semantic-search demo that embeds a text corpus once and ranks it against user queries.

---

## API endpoint changes (v0.10.0)

Foundry Local CLI **0.10.0** (SDK **1.10**) reorganised the REST API.
The module detects the active version via `Get-FoundryVersion` and automatically routes each request to the correct path — no manual changes are required.

| Action | Old path (`< 0.10.0`) | New path (`≥ 0.10.0`) |
|---|---|---|
| Service status | `GET /openai/status` | `GET /status` |
| Full model catalogue | `GET /foundry/list` | `GET /v1/models` |
| Loaded models | `GET /openai/models` | `GET /models/loaded` |
| Load a model | `POST /openai/load/{name}` | `GET /models/load/{name}` |
| Unload a model | `POST /openai/unload/{name}` | `GET /models/unload/{name}` |
| Download a model | `POST /openai/download` | *(removed — `Save-FoundryModel` now downloads through `foundry model download`)* |
| Token count | `POST /v1/chat/completions/tokenizer/encode/count` | *(removed — `New-FoundryChat -CountTokenOnly` now reads the `usage` field returned by the chat completion endpoint instead)* |
| Chat completion | `POST /v1/chat/completions` | `POST /v1/chat/completions` *(unchanged; response now includes a `usage` field)* |
| Audio transcription | *(not available — `foundry transcribe` CLI)* | `POST /v1/audio/transcriptions` *(0.11.0+, JSON body with a local `filename`)* |
| Embeddings | *(not available)* | `POST /v1/embeddings` |

SDK mode (CLI absent) is treated as `≥ 0.10.0` and uses the new paths.
