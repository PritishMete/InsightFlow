/* Preload the provider on sign-in; render a fresh challenge only on an auth action. */
(() => {
  "use strict";
  // Bound the opaque hCaptcha response independently of the Google routing tag.
  const maxHCaptchaLength = 16384;
  let pending = false;
  let loading;
  function loadProvider() {
    if (loading) return loading;
    if (typeof window.hcaptcha?.render === "function") return Promise.resolve(window.hcaptcha);
    const attempt = new Promise((resolve, reject) => {
      const script = document.createElement("script");
      let finished = false;
      const timer = window.setTimeout(() => finish(false), 15000);
      function finish(ok) {
        // Ignore stale load/error events from a timed-out provider script.
        if (finished) return;
        finished = true;
        window.clearTimeout(timer);
        script.onload = null;
        script.onerror = null;
        if (!ok) {
          script.remove();
          reject(new Error("CAPTCHA provider unavailable"));
          return;
        }
        resolve(window.hcaptcha);
      }
      // Wait for hCaptcha's explicit ready callback, not just the script download.
      window.insightFlowHCaptchaReady = () => finish(typeof window.hcaptcha?.render === "function");
      script.src = "https://js.hcaptcha.com/1/api.js?render=explicit&recaptchacompat=off&onload=insightFlowHCaptchaReady";
      script.async = true;
      script.fetchPriority = "high";
      script.onerror = () => finish(false);
      try {
        document.head.appendChild(script);
      } catch (_) {
        finish(false);
      }
    });
    loading = attempt;
    attempt.catch(() => { if (loading === attempt) loading = undefined; });
    return attempt;
  }

  // Establish the verifier's connection while the user works on the puzzle.
  // No HTTP request, credentials or challenge data are sent by this hint.
  function prepareVerifier(origin) {
    if (!origin) return;
    try {
      const url = new URL(origin);
      if (url.protocol !== "https:" || url.username || url.password) return;
      const link = document.createElement("link");
      link.rel = "preconnect";
      link.crossOrigin = "anonymous";
      link.href = url.origin;
      document.head.appendChild(link);
      return link;
    } catch (_) { /* Optional optimization, never a verification decision. */ }
  }

  function request(siteKey, action, onDiagnostic, verifierOrigin) {
    if (pending || typeof siteKey !== "string" || !siteKey.trim() ||
        typeof action !== "string" || !/^[a-z_]{1,32}$/.test(action)) {
      return Promise.reject(new Error("CAPTCHA request unavailable"));
    }
    pending = true;
    const previousFocus = document.activeElement;
    return new Promise((resolve, reject) => {
      const dialog = document.createElement("dialog");
      // hCaptcha puts the puzzle outside its widget. A modal dialog would make it inert.
      const backdrop = document.createElement("div");
      Object.assign(backdrop.style, {position: "fixed", inset: "0", zIndex: "10000", background: "rgba(0,0,0,.58)"});
      const heading = document.createElement("h2");
      const description = document.createElement("p");
      const host = document.createElement("div");
      const cancel = document.createElement("button");
      let provider;
      let widgetId;
      let timer;
      let progressTimer;
      let connection;
      const reported = new Set();
      let settled = false;

      dialog.setAttribute("aria-labelledby", "insightflow-captcha-title");
      dialog.setAttribute("aria-describedby", "insightflow-captcha-description");
      Object.assign(dialog.style, {
        position: "fixed", inset: "0", zIndex: "10001",
        boxSizing: "border-box", width: "min(420px, calc(100vw - 32px))",
        maxHeight: "calc(100vh - 32px)", overflow: "auto", padding: "24px",
        border: "1px solid #2B3344", borderRadius: "16px",
        background: "#151922", color: "#F3F5FA", margin: "auto",
        fontFamily: "Inter, system-ui, sans-serif", colorScheme: "dark"
      });
      heading.id = "insightflow-captcha-title";
      heading.textContent = "Verify that you're human";
      Object.assign(heading.style, {fontSize: "20px", fontWeight: "600", margin: "0 0 12px"});
      description.id = "insightflow-captcha-description";
      description.textContent = "Complete the security check to continue.";
      Object.assign(description.style, {fontSize: "14px", lineHeight: "1.5", color: "#A6B0C3", margin: "0 0 20px"});
      Object.assign(host.style, {minHeight: "65px", display: "flex", justifyContent: "center", alignItems: "center"});
      host.setAttribute("aria-live", "polite");
      host.textContent = "Loading security check…";
      cancel.type = "button";
      cancel.textContent = "Cancel";
      Object.assign(cancel.style, {
        display: "block", width: "100%", marginTop: "20px", minHeight: "44px",
        border: "1px solid #2B3344", borderRadius: "12px", cursor: "pointer",
        background: "#1C2230", color: "#F3F5FA", fontSize: "14px"
      });

      function removeWidget() {
        const id = widgetId;
        widgetId = undefined;
        if (provider && id !== undefined) {
          try { provider.remove(id); } catch (_) { /* already removed */ }
        }
      }

      function report(code) {
        if (settled || reported.size >= 4 || reported.has(code)) return;
        reported.add(code);
        try { if (typeof onDiagnostic === "function") onDiagnostic(code); } catch (_) {}
      }

      function finish(token, failure) {
        if (settled) return;
        settled = true;
        pending = false;
        window.clearTimeout(timer);
        window.clearTimeout(progressTimer);
        connection?.remove();
        removeWidget();
        if (dialog.open) dialog.close();
        dialog.remove();
        backdrop.remove();
        try { if (previousFocus && previousFocus.focus) previousFocus.focus(); } catch (_) {}
        if (failure) {
          const code = typeof failure === "string" ? failure : "provider_unavailable";
          // Only an allowlisted diagnostic code, never tokens or provider payloads.
          window.console?.warn("[InsightFlow CAPTCHA]", code);
          const error = new Error("CAPTCHA verification unavailable");
          error.captchaCode = code;
          reject(error);
        } else resolve(token);
      }
      cancel.addEventListener("click", () => finish("", false));
      dialog.addEventListener("cancel", event => {
        event.preventDefault();
        finish("", false);
      });
      dialog.addEventListener("close", () => finish("", false));
      dialog.append(heading, description, host, cancel);
      dialog.addEventListener("keydown", event => {
        if (event.key === "Escape") { event.preventDefault(); finish("", false); }
      });
      document.body.appendChild(backdrop);
      document.body.appendChild(dialog);
      try { dialog.show(); } catch (_) { finish("", "dialog_unavailable"); return; }
      // Close abandoned challenges without authorizing the request.
      timer = window.setTimeout(() => finish("", "challenge_timeout"), 180000);
      progressTimer = window.setTimeout(() => {
        if (settled) return;
        description.textContent = "If the puzzle hasn't opened, check the box or cancel and try again.";
        report("challenge_slow");
      }, 30000);

      // WebView2 sometimes starts a challenge during a failed preload.
      // Retry only a script load failure, never replay a challenge or login.
      const ready = loadProvider().catch(error => {
        if (!window.__insightFlowReport || settled) throw error;
        return loadProvider();
      });
      ready.then(api => {
        if (settled) return;
        provider = api;
        host.textContent = "";
        description.textContent = "Check the box and complete the hCaptcha challenge to continue.";
        const id = api.render(host, {
          sitekey: siteKey.trim(),
          theme: "dark",
          size: window.innerWidth < 390 ? "compact" : "normal",
          "open-callback": () => {
            if (settled) return;
            // Time spent answering an open puzzle is not provider latency.
            window.clearTimeout(progressTimer);
            description.textContent = "Complete the image challenge to continue.";
            connection ??= prepareVerifier(verifierOrigin);
          },
          callback: token => {
            if (settled) return;
            if (typeof token !== "string" || !token.trim()) {
              finish("", "invalid_token");
            } else if (token.length > maxHCaptchaLength) {
              finish("", "token_too_long");
            } else {
              finish(token, false);
            }
          },
          "error-callback": code => {
            const known = ["network-error", "challenge-error", "challenge-closed",
              "challenge-expired", "internal-error", "invalid-data", "rate-limited"];
            const safe = known.includes(code) ? "hc_" + code.replaceAll("-", "_") : "provider_unavailable";
            finish("", window.__insightFlowReport ? safe : "provider_unavailable");
          },
          "expired-callback": () => finish("", "challenge_expired"),
          "chalexpired-callback": () => finish("", "interactive_timeout"),
          "close-callback": () => finish("", false),
        });
        // Handle synchronous callbacks as well as stale callbacks after close.
        if (!settled) widgetId = id;
        else if (id !== undefined) {
          try { api.remove(id); } catch (_) {}
        }
      }, () => finish("", "script_load_failed"))
        .catch(() => finish("", "render_failed"));
    });
  }

  // Only the Google verifier needs a provider tag. Supabase expects the raw token.
  function requestOutcome(siteKey, action, onDiagnostic, verifierOrigin) {
    return request(siteKey, action, onDiagnostic, verifierOrigin).then(
      token => JSON.stringify({token: token && action === "google_sign_in" ? "hcaptcha:" + token : token}),
      error => JSON.stringify({error: error.captchaCode || "provider_unavailable"})
    );
  }

  // Fetch only the public provider script, not a widget or token, before use.
  // A failed preload clears the shared promise so the actual request can retry.
  function preload() {
    return loadProvider().then(() => true, () => false);
  }

  window.InsightFlowAuthCaptcha = Object.freeze({request, requestOutcome, preload});
})();
