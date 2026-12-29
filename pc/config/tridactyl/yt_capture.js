// Grab the current YouTube video + playback time and hand it to addytimg.py.
//
// Two cases:
//  - YouTube itself: read currentTime from the <video> element.
//  - YouTube embedded in an iframe (e.g. khanacademy.org): the <video> is in a
//    cross-origin iframe, so read the video id from the iframe/link and the
//    elapsed time from whatever the page exposes (Khan has two players).

const parseClock = s => {
    const m = (s || "").match(/\d+(?::\d+){1,2}/);
    if (!m) return null;
    return m[0].split(":").reduce((acc, n) => acc * 60 + Number(n), 0);
};

const videoId = href => {
    try {
        const u = new URL(href, location.href);
        if (u.hostname.endsWith("youtu.be")) return u.pathname.split("/").filter(Boolean)[0];
        if (u.pathname.startsWith("/embed/")) return u.pathname.split("/")[2];
        return u.searchParams.get("v");
    } catch (e) {
        return null;
    }
};

// "0:03", "1:02:03", or Khan's hidden "Current time:6:33Total duration:7:17"
const timeFromText = text => {
    const m = (text || "").match(/Current time:\s*(\d+(?::\d+){1,2})/i);
    return parseClock(m ? m[1] : text);
};

const currentTime = () => {
    const el =
        document.querySelector(".ytwPlayerTimeDisplayTimeElapsed") ||
        document.querySelector('[data-testid="video-time-hidden"]');
    if (el) return timeFromText(el.textContent);

    // Last resort: the hidden screen-reader time anywhere on the page.
    const m = document.body.textContent.match(/Current time:\s*(\d+(?::\d+){1,2})/i);
    return m ? parseClock(m[1]) : null;
};

const embeddedVideoId = () => {
    const iframe = document.querySelector("iframe[data-youtubeid]");
    if (iframe) return iframe.getAttribute("data-youtubeid");

    const embed = document.querySelector(
        'iframe[src*="youtube.com/embed/"], iframe[src*="youtube-nocookie.com/embed/"]',
    );
    if (embed) return videoId(embed.src);

    const link = document.querySelector('a[href*="youtube.com/watch"]');
    return link ? videoId(link.href) : null;
};

let url = null;

const vid = document.querySelector("video");
if (vid) {
    // Normal YouTube page: use the real player position.
    const u = new URL(window.location.href);
    u.searchParams.set("t", Math.floor(vid.currentTime) || 0);
    url = u.href;
} else {
    const id = embeddedVideoId();
    if (id) {
        const u = new URL("https://www.youtube.com/watch");
        u.searchParams.set("v", id);
        u.searchParams.set("t", currentTime() || 0);
        url = u.href;
    }
}

if (!url) {
    tri.excmds.fillcmdline_tmp(3000, "No YouTube video found on this page.");
} else {
    // Escape single quotes in the URL for safe shell execution
    const safeUrl = url.replace(/'/g, "'\\''");

    // Pass the modified URL to the python script via Tridactyl's native messenger
    // **** the py file saves it to /tmp/addytimg.log by default *****
    tri.excmds.exclaim_quiet(`echo '${safeUrl}' | /home/ixdire/Water/crap/scripts/yt/addytimg.py`);
    // tri.excmds.exclaim_quiet(`echo '${safeUrl}' | /home/ixdire/Water/crap/scripts/yt/addytimg.py --cookie firefox`);
}
