@'

# Project Rules: Folio — AI PDF Flashcard Generator (Flutter, Android-Only)

## Mandatory Reading Order

1. Read `UI.md` BEFORE creating or modifying any widget, theme, color, or screen. Every UI element must strictly obey `UI.md` (2-color tonal palette only: Warm Sepia Paper + Botanical Sage Green).
2. Follow all architecture, performance, and zero-cost rules below.

## Environment & Commands

- Target platform: Android (`android/`).
- Analyze code: `flutter analyze`
- Run tests: `flutter test`
- Build release APK: `flutter build apk --release`

## Core Product Rules (Zero-Cost & Zero-Account)

- **No Sign-In / No Cloud Backend:** Never add login screens, Firebase, or user accounts.
- **5 Built-In AI Modes (All Free):**
  1. `On-Device Offline` (`llamadart` running local GGUF models)
  2. `Google AI Studio (Gemini Free)` (`https://generativelanguage.googleapis.com/v1beta/openai/chat/completions`, default `gemini-3.5-flash-lite`)
  3. `Groq Free Plan` (`https://api.groq.com/openai/v1/chat/completions`, default `openai/gpt-oss-20b`)
  4. `OpenRouter Free` (`https://openrouter.ai/api/v1/chat/completions`, default `openrouter/free`)
  5. `Custom / Local Ollama` (user-entered Base URL & model name)
- Store user-pasted API keys locally via `flutter_secure_storage`.

## 6 GB RAM Mobile Constraints (CRITICAL)

- On-device inference uses `llamadart` with GGUF models downloaded on demand to `getApplicationSupportDirectory()/models/`.
- Never keep the GGUF model loaded in RAM when leaving the generation flow; dispose/unload immediately in a `finally` block.
- Cap context size to `n_ctx = 2048` and split PDFs into 650-word chunks (80-word overlap) so peak RAM stays under 1.5 GB.
- Append `/no_think` to Qwen3 prompts and strip any `<think>...</think>` blocks or markdown fences before `jsonDecode`.

## Architecture & Packages

- State management: `flutter_riverpod` (`Notifier` / `AsyncNotifier` / `Provider`—no `build_runner`).
- Database: `sqflite` (`decks`, `cards`, `review_logs`).
- Spaced repetition: `fsrs` (`Scheduler`, `Card`, `Rating`).
- PDF parsing: `syncfusion_flutter_pdf` (`PdfDocument`, `PdfTextExtractor`) + `file_picker`.
- Networking & Export: `dio`, `flutter_secure_storage`, `share_plus`.
  '@ | Out-File -FilePath "F:\projects\pdf_flashcards_ai_app\AGENTS.md" -Encoding utf8
