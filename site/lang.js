// Sends a first-time visitor whose browser prefers German to the German page. Nothing is stored: a
// visitor who chose a language arrives with ?lang=… and is left where they are. The site works the same
// without this script.
(function () {
  var onGerman = document.documentElement.lang === "de";
  var chosen = /[?&]lang=/.test(window.location.search);
  var fromThisSite = document.referrer.indexOf(window.location.origin) === 0;
  if (onGerman || chosen || fromThisSite) { return; }
  var preferred = (navigator.languages && navigator.languages[0]) || navigator.language || "";
  if (preferred.toLowerCase().indexOf("de") === 0) {
    window.location.replace("de/");
  }
})();
