(async () => {
  try {
    const getCookie = (name) => {
      const m = document.cookie.match(new RegExp("(?:^|;\\s*)" + name + "=([^;]*)"));
      return m ? decodeURIComponent(m[1]).replace(/%2C/gi, ",") : null;
    };

    let userId = null;
    let appToken = null;

    const infoRaw = getCookie("hm-user-login-info");
    if (infoRaw) {
      const info = JSON.parse(infoRaw);
      userId = info.token_info?.user_id || info.user_id;
      appToken = info.token_info?.app_token || info.app_token;
    }
    if (!userId || !appToken) {
      userId = userId || getCookie("userid");
      appToken = appToken || getCookie("apptoken");
    }
    if (!userId || !appToken) {
      console.log("Cookies visible on this page:", document.cookie);
      throw new Error("Could not find Zepp login cookies. Make sure you are signed in on watchface.zepp.com.");
    }

    console.log("Found User ID:", userId);

    const hosts = [
      "api-mifit-us3.zepp.com",
      "api-mifit-sg.zepp.com",
      "api-mifit-de2.zepp.com",
      "api-mifit-ru.zepp.com",
      "api-mifit-cn2.zepp.com"
    ];

    const params = new URLSearchParams({
      appid: "2882303761517383915",
      channel: "play",
      enableMultiDevice: "true",
      device_type: "android_phone",
      cv: "151262_8.7.1-play",
      device: "android_33",
      v: "2.0",
      lang: "en_US",
      country: "US"
    });

    for (const host of hosts) {
      try {
        const url = "https://" + host + "/users/" + userId + "/devices?" + params.toString();
        const res = await fetch(url, {
          method: "GET",
          headers: {
            "User-Agent": "Zepp/8.5.3-play (2201116SG; Android 12; Density/2.525)",
            apptoken: appToken,
            channel: "play",
            appname: "com.huami.midong",
            appplatform: "android_phone",
            cv: "151262_8.7.1-play",
            v: "2.0",
            lang: "en_US",
            country: "US",
            "hm-privacy-diagnostics": "false",
            "hm-privacy-ceip": "true"
          }
        });
        const data = await res.json();
        const items = data && data.items ? data.items : [];
        if (items.length > 0) {
          console.log("=== FOUND DEVICES on " + host + " ===");
          console.log(JSON.stringify(items, null, 2));
          for (const d of items) {
            let extra = {};
            try { extra = JSON.parse(d.additionalInfo || "{}"); } catch (_) {}
            console.log("MAC:", d.macAddress, "| Active:", d.activeStatus, "| AUTH_KEY:", extra.auth_key || "(missing)");
          }
          return;
        }
      } catch (err) {
        console.warn("Host " + host + " failed:", err.message);
      }
    }

    throw new Error("Signed in, but no linked devices were returned from any Zepp region server.");
  } catch (e) {
    console.error("ERROR:", e);
    alert(e.message);
  }
})();
