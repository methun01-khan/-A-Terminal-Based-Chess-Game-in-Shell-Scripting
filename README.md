# -A-Terminal-Based-Chess-Game-in-Shell-Scripting
<img width="866" height="536" alt="chessgame-1" src="https://github.com/user-attachments/assets/db549d20-c563-4612-981f-259552bdbb78" />
<img width="825" height="814" alt="chessgame-3" src="https://github.com/user-attachments/assets/6144d363-f60d-4371-a980-d7aabc7f1b24" />
<img width="854" height="871" alt="chessgame-2" src="https://github.com/user-attachments/assets/0f708ba3-9a0c-4e0d-827d-973df9a380cb" />
<img width="920" height="876" alt="chessgame-4" src="https://github.com/user-attachments/assets/6741e2a3-980f-4953-ab73-63a23d965c9e" />
<img width="871" height="891" alt="chessgame-5" src="https://github.com/user-attachments/assets/67500b42-161a-434f-9d62-a8fcbbd1e868" />



A complete, rule-compliant chess game running entirely in the Linux terminal—no graphics, no external libraries, just Shell Scripting.

Table of Contents
Overview

Key Features

Requirements

Installation

Usage

Command Reference

Project Structure

Architecture

Algorithms

Testing

Performance Evaluation

Limitations

Future Work

References

Authors

License

Overview
TermiChess is a fully functional, terminal-based chess game written entirely in Bash (Shell Scripting). It runs in the Linux terminal and supports two-player gameplay between human players. The game uses ANSI escape codes for board rendering and Unicode chess symbols for piece display, delivering a clear, intuitive interface without any graphical dependencies.

This project demonstrates that Shell Scripting—traditionally used for automation and file processing—can successfully implement a complex, rule-based, interactive application. It integrates complete chess rule enforcement, state management, undo/redo history, player clocks, and save/load persistence into a single, cohesive command-line application.

Key Features
Category	Feature	Description
Rules	Legal Move Validation	Piece-specific movement validation for all chess pieces
Rules	Special Moves	Castling, en passant capture, and pawn promotion
Rules	Game States	Check, checkmate, and stalemate detection
State	Undo / Redo	Stack-based state reversal and reapplication
State	Move History	Complete move log displayed in the interface
State	Save / Load	Game state persistence via text files
Timing	Player Clocks	Turn-based time tracking for both players
UI	ANSI Color Interface	Colored board with Unicode pieces and move highlights
Control	Resignation	Clean exit with winner declaration
Requirements
Requirement	Details
Operating System	Linux (or any Unix-like system)
Shell	Bash 4.0 or higher
Terminal	ANSI-compatible terminal with Unicode support
Dependencies	None — pure Bash, no external libraries
Installation
bash
# 1. Clone the repository
git clone https://github.com/your-username/termichess.git

# 2. Navigate to the project directory
cd termichess

# 3. Make the script executable
chmod +x chess.sh

# 4. Run the game
./chess.sh
Usage
bash
./chess.sh
Moves are entered using algebraic notation (e.g., e2 e4).

The board updates after each turn with move highlights.

Type commands at the prompt for additional actions (see below).

Command Reference
Command	Description	Example
<from> <to>	Move a piece using algebraic notation	e2 e4
undo	Undo the previous move	undo
redo	Redo the undone move	redo
save	Save the current game state to a file	save
load	Load a previously saved game state	load
history	Display the full move history	history
resign	Resign the current game	resign
Project Structure
text
termichess/
├── chess.sh              # Main game script
├── saves/                # Saved game state files
│   └── game_YYYYMMDD.txt # Example save file
├── docs/                 # Report and supporting documents
├── README.md             # Project documentation
└── LICENSE               # License information
Architecture
The game is implemented using a structured, modular design with several functional components:

Component	Responsibility
Board Representation	1D array of 64 elements; uppercase = white pieces, lowercase = black pieces
Game Logic & Rules	Conditional logic for move validation, castling, en passant, promotion, and game state
User Interface	Terminal rendering via ANSI escape codes and box-drawing characters
State Management	Stack-like arrays for undo/redo, move history, turn control, and clocks
Persistence	Text-file-based game state saving and loading
User Interaction	Keyboard input using algebraic chess notation
Algorithms
The core logic is organized into seven algorithms:

Game Initialization — Set up the board array, player turn, move counter, clocks, castling rights, en passant status, and clear history stacks.

Board Rendering — Clear the screen, draw the grid with box-drawing characters, apply ANSI colors, and display Unicode pieces, history, status, and clocks.

Move Input & Validation — Read input, convert algebraic notation to board indices, verify turn and ownership, validate piece-specific rules, and reject illegal moves.

Move Execution — Save the current state, update the board array, handle special moves, and update history, clocks, and turn control.

Check / Checkmate / Stalemate Detection — Locate the king, test all opponent moves for check, and declare checkmate or stalemate when no legal moves exist.

Undo / Redo — Store states before moves, restore previous states on undo, and reapply stored states on redo.

Save / Load Game — Serialize complete game state to a file on save and restore it on load.

Testing
The project was tested in a Linux terminal using Bash across four categories:

Testing Category	Scope	Status
Functional Testing	Piece movement, special moves, check/checkmate/stalemate	✅ Passed
Usability Testing	Display, colors, Unicode pieces, history and status panels	✅ Passed
Edge Case Testing	Undo/redo, illegal moves, promotions, board boundaries	✅ Passed
Persistence Testing	Save/load accuracy and full state restoration	✅ Passed
Performance Evaluation
Results Analysis:

✅ Move Validation — All piece movements accurately validated; illegal moves rejected

✅ Special Moves — Castling, en passant, and pawn promotion implemented and tested

✅ Game States — Check, checkmate, and stalemate detection worked consistently

✅ Undo/Redo & History — Move history panel and undo/redo operations reflected prior states correctly

✅ UI & Display — Board rendered correctly with ANSI colors, Unicode pieces, labels, and highlights

✅ Clocks — Player clocks incremented correctly during each turn

✅ Save/Load — Game state saved and restored accurately without data loss

The game operates reliably within the terminal environment and meets all stated design goals.

Limitations
Local two-player only — No AI opponent and no network or online multiplayer support

Keyboard-only input — No mouse interaction

Terminal-dependent UI — Appearance may vary across terminal emulators and screen sizes

Simplified path-blocking — Some movement-blocking edge cases are simplified due to scripting limitations

Text-only presentation — No graphics and no sound

Future Work
AI-based single-player mode with move-evaluation algorithms

Networked multiplayer for LAN and online gaming

Improved UI/UX with mouse interaction, board scaling, and theme customization

PGN support (Portable Game Notation) for saving, loading, and sharing games

Advanced history and time controls for competitive play

References
GNU Bash Manual, Free Software Foundation. https://www.gnu.org/software/bash/manual/bash.html

FIDE – Laws of Chess 2023, FIDE Handbook. https://www.fide.com/FIDE/handbook/LawsOfChess.pdf

TChess – Play Chess in the Terminal, PyPI. https://pypi.org/project/tchess/

"ANSI escape code," Wikipedia. https://en.wikipedia.org/wiki/ANSI_escape_code

Authors
Name	Student ID
Md Methun Hossain	232002210
