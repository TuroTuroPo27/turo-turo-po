# Turo Turo Po — MVP starter

Launch area: Angat, Bulacan  
Initial delivery model: distance-based fixed fee bands  
Payment at launch: Cash on delivery

## Files
- `index.html` — responsive customer home-screen prototype with sample restaurants, sample menu, search, categories, cart and demo COD checkout.
- `supabase_schema.sql` — starter PostgreSQL/Supabase schema for profiles, customer addresses, restaurants, menus, distance fee bands, riders, orders and rider assignments.

## Preview
Open `index.html` in a browser. The cart works locally; checkout is a demo alert and does not create a real order yet.

## Database setup
1. Create a Supabase project.
2. Open SQL Editor.
3. Paste and run `supabase_schema.sql`.
4. Configure Supabase Auth providers and storage buckets.
5. Before launch, implement trusted checkout and status-change Edge Functions/RPCs and complete the admin authorization policies.

## Important
All restaurant names, food items, prices and displayed delivery fees in the prototype are placeholders for demonstration. Confirm participating Angat restaurants and actual pricing before publishing. The sample UI fee is not yet calculated from the database distance bands.
