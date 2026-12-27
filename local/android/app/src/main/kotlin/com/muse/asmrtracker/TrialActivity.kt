package com.muse.asmrtracker

import android.annotation.SuppressLint
import android.app.Activity
import android.graphics.Color
import android.os.Bundle
import android.view.ViewGroup
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.widget.TextView

class TrialActivity : Activity() {
    private lateinit var web: WebView

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val url = intent.getStringExtra("url") ?: "https://asmr-300.com/works"
        val root = FrameLayout(this).apply { setBackgroundColor(Color.rgb(250, 247, 242)) }
        web = WebView(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.mediaPlaybackRequiresUserGesture = false
            settings.loadWithOverviewMode = true
            settings.useWideViewPort = true
            settings.builtInZoomControls = false
            settings.textZoom = 100
            webChromeClient = WebChromeClient()
            webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(
                    view: WebView, request: WebResourceRequest): Boolean {
                    // keep navigation (incl. work/play pages) inside adapted view
                    return false
                }
                override fun onPageFinished(view: WebView, u: String) {
                    view.evaluateJavascript(ADAPT_JS, null)
                }
            }
        }
        val close = TextView(this).apply {
            text = "✕"
            textSize = 18f
            setTextColor(Color.rgb(42, 37, 33))
            setPadding(36, 18, 36, 18)
            setBackgroundColor(Color.argb(230, 255, 253, 250))
            setOnClickListener { finish() }
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                gravity = android.view.Gravity.TOP or android.view.Gravity.END
                topMargin = 24; rightMargin = 24
            }
        }
        root.addView(web); root.addView(close)
        setContentView(root)
        web.loadUrl(url)
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        if (web.canGoBack()) web.goBack() else super.onBackPressed()
    }

    override fun onDestroy() { web.destroy(); super.onDestroy() }

    companion object {
        // Responsive adaptation for phone/tablet: no horizontal overflow,
        // large tap targets, player bar clear of edges, track rows tall.
        private val ADAPT_JS = """
(function(){
  if(window.__asmrAdapt)return; window.__asmrAdapt=1;
  var css=[
   'html,body{overflow-x:hidden!important;max-width:100vw!important}',
   'img,video{max-width:100%!important;height:auto}',
   '.q-page,.q-layout{max-width:100vw!important}',
   '.q-btn,button,a.q-item{min-height:44px!important}',
   '.q-item{min-height:54px!important;padding-top:10px!important;padding-bottom:10px!important}',
   '.q-footer{padding-bottom:env(safe-area-inset-bottom)!important}',
   '.q-footer .q-btn{min-width:48px!important;min-height:48px!important}',
   '.q-slider{min-height:36px!important}',
   '.q-card{max-width:100%!important}',
   '@media (max-width:700px){.q-page{padding-left:8px!important;padding-right:8px!important}}',
   '@media (min-width:701px){.q-page{max-width:1100px!important;margin:0 auto!important}}'
  ].join('');
  function add(){var s=document.createElement('style');s.textContent=css;(document.head||document.documentElement).appendChild(s);}
  add();
  new MutationObserver(function(){if(!document.querySelector('style[data-asmr]')){var s=document.createElement('style');s.setAttribute('data-asmr','1');s.textContent=css;(document.head||document.documentElement).appendChild(s);}})
    .observe(document.documentElement,{childList:true,subtree:true});
})();
""".trimIndent()
    }
}
