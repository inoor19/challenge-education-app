<?php

namespace App\Support;

/**
 * The Arabic RTL email used for every 6-digit code the app sends
 * (password reset and email verification).
 */
class CodeEmail
{
    public static function html(string $name, string $code, string $intro, int $minutes): string
    {
        $name = e($name);
        $intro = e($intro);

        return <<<HTML
<div dir="rtl" style="font-family:Tahoma,Arial,sans-serif;max-width:480px;margin:auto;padding:24px;color:#202124">
  <h2 style="margin:0 0 12px">ساحة التنافس</h2>
  <p>مرحباً {$name}،</p>
  <p>{$intro}</p>
  <p style="font-size:32px;font-weight:bold;letter-spacing:8px;text-align:center;background:#F3ECF0;border-radius:12px;padding:16px;direction:ltr">{$code}</p>
  <p>الرمز صالح لمدة {$minutes} دقيقة.</p>
  <p style="color:#6F7177;font-size:13px">إذا لم تطلب ذلك، تجاهل هذه الرسالة.</p>
</div>
HTML;
    }
}
