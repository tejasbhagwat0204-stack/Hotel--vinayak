# HOTEL VINAYAK Billing

## Files
- index.html - the complete billing website (single file, no install needed)
- manifest.json, sw.js, icon-*.png - make it an installable app (PWA)
- supabase-schema.sql - database for the future cloud-sync version (NOT used by index.html yet)

## Run on your computer
Double-click index.html. It needs internet for the QR and PDF libraries.

## Put it online (Vercel)
1. Create a GitHub repository and upload index.html to it.
2. On vercel.com choose Add New > Project, import the repository, and press Deploy.
3. Open the Vercel link on your phone and use Add to Home Screen.

## Important
- Products and bills are stored in the browser of the device you use. Other devices will not see them.
- Use Settings > Export JSON regularly to back up.
- Cloud sync across devices needs the Supabase version (supabase-schema.sql is ready for it).

## Install as an app
After deploying to Vercel (https link):
- Android Chrome: menu (three dots) > Install app
- iPhone Safari: Share > Add to Home Screen
The app opens offline after the first visit. Installing does not work from Live Server or a file on your computer.
