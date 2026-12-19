"""Hébergeurs partagés : le domaine entier ne doit JAMAIS être bloqué, seulement l'URL exacte.

Même quand ils figurent dans l'allowlist (github.com, raw.githubusercontent.com...), leurs URLs
exactes avec un chemin sont admises : c'est là que les flux listent les malwares hébergés."""

SHARED_HOSTS = frozenset(
    """
    github.io gitlab.io blogspot.com blogspot.fr blogspot.co.uk blogspot.de blogspot.es
    blogspot.it blogspot.com.br vercel.app netlify.app pages.dev workers.dev r2.dev
    herokuapp.com web.app firebaseapp.com appspot.com onrender.com fly.dev glitch.me
    repl.co replit.app surge.sh ngrok.io ngrok-free.app trycloudflare.com duckdns.org
    wixsite.com weebly.com wordpress.com webflow.io carrd.co godaddysites.com
    myshopify.com notion.site framer.website typedream.app 000webhostapp.com
    infinityfreeapp.com rf.gd epizy.com azurewebsites.net blob.core.windows.net
    cloudfront.net s3.amazonaws.com storage.googleapis.com firebasestorage.googleapis.com
    sites.google.com docs.google.com drive.google.com ipfs.io 1drv.ms sharepoint.com
    dropbox.com dropboxusercontent.com github.com githubusercontent.com gitlab.com
    bitbucket.org codeberg.org sourceforge.net huggingface.co supabase.co aliyuncs.com
    myqcloud.com oraclecloud.com customer-oci.com web.core.windows.net
    jsdelivr.net discordapp.com pastebin.com mediafire.com mega.nz archive.org
    """.split()
)
