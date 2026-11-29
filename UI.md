@'

# UI & Design System Contract (`UI.md`)

OpenCode MUST follow every color, typography, and component rule in this file. Do NOT introduce any third accent color (no default Material purple, blue, orange, or bright red).

## 1. Strict 2-Color Tonal System

### Color 1: Warm Sepia Paper (Neutrals)

- **Light Mode:**
  - `bgPrimary`: `#FBF6EC` (Scaffold background — warm cream paper)
  - `surfaceCard`: `#F3ECE0` (Flashcards, deck cards, sheets)
  - `surfaceElevated`: `#EAE1D2` (Input fields, inactive chips, segmented track)
  - `borderHairline`: `#DCD2C0` (1px borders and dividers)
  - `inkPrimary`: `#1F1D1A` (Headings and card questions)
  - `inkSecondary`: `#5C574F` (Subtitles, page numbers, helper text)
- **Dark Mode:**
  - `bgPrimary`: `#141311` (Scaffold background — warm espresso charcoal)
  - `surfaceCard`: `#1E1C19` (Flashcards, deck cards, sheets)
  - `surfaceElevated`: `#282521` (Input fields, inactive chips, segmented track)
  - `borderHairline`: `#36322D` (1px borders and dividers)
  - `inkPrimary`: `#EDE8DF` (Headings and card questions)
  - `inkSecondary`: `#A39D92` (Subtitles, page numbers, helper text)

### Color 2: Botanical Sage Green (Sole Accent & Tonal Shades)

- **Light Mode:**
  - `accentPrimary`: `#2F6B55` (Primary buttons, active tabs, progress fills)
  - `accentDeep`: `#214E3E` (Pressed states, "Easy" rating emphasis)
  - `accentTint`: `#DCEBE4` (Due badges, topic tags, selected chip fill)
  - `accentOnTint`: `#255745` (Text inside `accentTint` pills)
- **Dark Mode:**
  - `accentPrimary`: `#78B89E` (Primary buttons, active tabs, progress fills)
  - `accentDeep`: `#96CEB7` (Pressed states, "Easy" rating emphasis)
  - `accentTint`: `#1E332B` (Due badges, topic tags, selected chip fill)
  - `accentOnTint`: `#A7D7C3` (Text inside `accentTint` pills)

### Semantic Feedback Using Only the 2 Colors

- **4 FSRS Rating Buttons (Study Screen):** Style purely with tonal steps of the 2 colors—never rainbow colors:
  - `Again`: `surfaceElevated` fill + `borderHairline` border + `inkPrimary` text
  - `Hard`: `surfaceCard` fill + `accentPrimary` 1px border + `inkPrimary` text
  - `Good`: `accentTint` fill + `accentPrimary` 1px border + `accentOnTint` text
  - `Easy`: `accentPrimary` solid fill + `#FBF6EC` (light) / `#141311` (dark) text
- **Errors / Warnings:** Use `surfaceElevated` with a `2px` `inkPrimary` or `accentDeep` border and an exclamation icon—no harsh neon red.

## 2. Layout, Shape & Typography Rules

- **No Login / Zero Onboarding Wall:** App boots directly into `LibraryScreen`.
- **Tactile Index-Card Aesthetic:**
  - Cards use `BorderRadius.circular(16)` with a `1px` `borderHairline` border and `elevation: 0` (no heavy drop shadows).
  - Pills, tags, and segmented controls use `BorderRadius.circular(999)` or `12`.
  - Screen horizontal padding: `20.0`; vertical spacing between cards: `12.0`.
- **Typography:**
  - Use clean system sans-serif with generous line height (`1.45`) for card fronts/backs so textbook definitions are effortless to read.
  - Flashcard front text: `20sp`, `FontWeight.w600`, centered; back text: `16sp`, `FontWeight.w400`.
    '@ | Out-File -FilePath "F:\projects\pdf_flashcards_ai_app\UI.md" -Encoding utf8
