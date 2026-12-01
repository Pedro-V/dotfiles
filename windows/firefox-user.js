// Installed into the default Firefox profile by apply.ps1 (module "firefox").
// Cap best-effort site storage at 10 GiB (value in KiB). Each site then gets at most a fifth (2 GiB).
// Sites granted persistent storage are not limited by this; block that permission for sites that
// cache without bound (web.whatsapp.com): Ctrl+I > Permissions > Store data in persistent storage.
user_pref("dom.quotaManager.temporaryStorage.fixedLimit", 10485760);
