package com.brad0329.chaerok.phone

import android.app.Activity
import android.os.Bundle
import android.util.Log
import android.util.TypedValue
import android.view.Gravity
import android.widget.TextView

/**
 * F-116 개인정보 안내 화면 — 헬스 커넥트 권한 창의 링크(13 이하 `androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE`,
 * 14+ 매니페스트의 activity-alias `VIEW_PERMISSION_USAGE`)로 뜬다. 이 선언이 없으면 14+에서 권한이 부여되지 않는다(헬스 커넥트 문서).
 * Flutter 엔진 없이 고정 글 하나만 보인다 — 다른 앱도 열 수 있는 화면이라(13 이하 필터) 입력도, 인텐트 데이터 읽기도 없다. 뒤로 가면 닫힌다.
 */
class SleepPrivacyActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val pad = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, 24f, resources.displayMetrics).toInt()
        setContentView(TextView(this).apply {
            text = PRIVACY_TEXT
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f)
            gravity = Gravity.CENTER
            setPadding(pad, pad, pad, pad)
        })
        Log.i(TAG, "개인정보 안내 화면 열림")
    }

    companion object {
        private const val TAG = "SleepPrivacyActivity"
        const val PRIVACY_TEXT = "성공습관은 헬스 커넥트의 수면 기록을 읽어 이 폰 안에만 저장합니다. 밖으로 보내지 않습니다."
    }
}
