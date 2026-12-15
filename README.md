# Chkobba Tunisia

A lightweight, real-time, two-player Tunisian Chkobba web game.

## Stack
- Static HTML/CSS/JS frontend
- Supabase Postgres RPC + Realtime
- Vercel hosting (GitHub-connected deployment)

## Setup
1. Apply the SQL migration `create_chkobba_multiplayer_game` in the linked Supabase project.
2. Deploy this repository to Vercel.
3. Open the public URL, enter a nickname, create a room, and share the six-character code.

## Current MVP
- 1v1 rooms with six-character invite codes
- Turn-based server-side card actions
- Live table updates through Supabase Realtime
- Scoring: most cards, most diamonds, most sevens, seven of diamonds, and Scobas

The frontend uses only the Supabase publishable key. Never put a service-role key in browser code.

## Rules note
This is an initial playable rules implementation. Local Chkobba variants differ, and the scoring/combination rules should be validated with Tunisian players before a public competitive launch.
