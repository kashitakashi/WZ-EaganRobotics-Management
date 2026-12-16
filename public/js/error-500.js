// Plays the "Something went terribly wrong" clip on the custom 500 page
// (errors/500.html.pode). Browsers block autoplay with sound until the user
// has interacted with the site, so:
//   1. try to autoplay with sound
//   2. if the browser blocks it, play muted and show "Click for sound"
//   3. if even muted autoplay is blocked (or the YouTube API never loads),
//      show "Click to play"
// Kiosk Chrome started with --autoplay-policy=no-user-gesture-required
// plays with sound straight away.
(function () {
    if (!document.body.classList.contains('meme')) { return; }

    var holder = document.getElementById('wz-player');
    var tap = document.getElementById('wz-tap');
    var videoId = holder.getAttribute('data-video');
    var player = null;
    var ready = false;

    function showTap(title, note) {
        tap.firstChild.nodeValue = title + ' ';
        tap.querySelector('small').textContent = note;
        tap.classList.add('show');
    }

    function isPlaying() {
        return player && player.getPlayerState && player.getPlayerState() === 1;
    }

    tap.addEventListener('click', function () {
        tap.classList.remove('show');
        if (ready) {
            player.unMute();
            player.setVolume(100);
            player.playVideo();
        } else {
            // API never loaded: fall back to a plain embed, started by this click
            var frame = document.createElement('iframe');
            frame.src = 'https://www.youtube.com/embed/' + videoId + '?autoplay=1&rel=0';
            frame.allow = 'autoplay; encrypted-media; fullscreen';
            frame.allowFullscreen = true;
            holder.replaceWith(frame);
        }
    });

    window.onYouTubeIframeAPIReady = function () {
        player = new YT.Player('wz-player', {
            videoId: videoId,
            playerVars: { autoplay: 1, rel: 0, playsinline: 1 },
            events: {
                onReady: function () {
                    ready = true;
                    player.unMute();
                    player.setVolume(100);
                    player.playVideo();
                    // give the browser a moment to start or refuse playback
                    setTimeout(function () {
                        if (isPlaying() && !player.isMuted()) { return; }
                        player.mute();
                        player.playVideo();
                        setTimeout(function () {
                            if (isPlaying()) {
                                showTap('🔊 Click for sound', 'Your browser blocked autoplay with sound');
                            } else {
                                showTap('▶ Click to play', 'Your browser blocked autoplay');
                            }
                        }, 800);
                    }, 1200);
                }
            }
        });
    };

    var api = document.createElement('script');
    api.src = 'https://www.youtube.com/iframe_api';
    api.onerror = function () { showTap('▶ Click to play', 'Could not load the YouTube player'); };
    document.head.appendChild(api);
    // offline or blocked: still give the operator something to click
    setTimeout(function () { if (!ready && !tap.classList.contains('show')) { showTap('▶ Click to play', 'YouTube is slow to load'); } }, 6000);
})();
