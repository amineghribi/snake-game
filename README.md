# Tunisian Games

A lightweight, real-time multiplayer platform for Chkobba, Rummy, and Double-Six Draw Dominoes.

## Stack
- Static HTML/CSS/JS frontend
- Supabase Postgres RPC + Realtime
- Vercel hosting (GitHub-connected deployment)

## Setup
1. Apply the SQL migration `create_chkobba_multiplayer_game` in the linked Supabase project.
2. Deploy this repository to Vercel.
3. Open the public URL, enter a nickname, create a room, and share the six-character code.

## Current MVP
- Six-character private room codes and token-based player sessions
- Chkobba (2 players), Rummy (2–4 players), and Domino Draw (2–4 players)
- Server-validated turn-based actions and private hands
- Live room updates through Supabase Realtime
- Domino uses a Double-Six set, individual scoring, and a bilingual English/Arabic interface

The frontend uses only the Supabase publishable key. Never put a service-role key in browser code.

## Rules note
This is an initial playable rules implementation. Local Chkobba variants differ, and the scoring/combination rules should be validated with Tunisian players before a public competitive launch.
