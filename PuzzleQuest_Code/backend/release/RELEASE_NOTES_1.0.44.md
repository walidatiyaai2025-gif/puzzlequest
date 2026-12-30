# PuzzleQuest backend 1.0.44

Fix: a fully placed attempt whose completing sync was lost now completes when the world catalog opens, unlocking the next stage. Adds an owner-only repair in Admin > Players & Progress for a locally completed picture stuck at "reward awaiting sync": it completes the latest unfinished normal attempt through the normal finish path (progress, unlock and one-time coins), with no manual database edit.
