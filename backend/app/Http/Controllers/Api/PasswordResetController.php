<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\User;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Mail;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\Str;
use Illuminate\Validation\ValidationException;

/**
 * "Forgot password" with a 6-digit email code instead of a link: a code
 * works the same on iOS and Android without deep-link setup.
 */
class PasswordResetController extends Controller
{
    private const CODE_TTL_MINUTES = 15;

    private const RESEND_COOLDOWN_SECONDS = 60;

    private const MAX_WRONG_ATTEMPTS = 5;

    // Same reply whether or not the email has an account, so the endpoint
    // can't be used to discover which emails are registered.
    private const GENERIC_SENT_MESSAGE = 'إذا كان هذا البريد مسجلاً لدينا، فقد أرسلنا إليه رمز التحقق.';

    public function sendCode(Request $request): JsonResponse
    {
        $validated = $request->validate([
            'email' => ['required', 'email', 'max:255'],
        ]);

        $email = Str::lower(trim($validated['email']));
        $cooldownKey = 'password-reset-send:'.$email;

        if (RateLimiter::tooManyAttempts($cooldownKey, 1)) {
            $seconds = RateLimiter::availableIn($cooldownKey);

            throw ValidationException::withMessages([
                'email' => ["يرجى الانتظار {$seconds} ثانية قبل طلب رمز جديد."],
            ]);
        }

        RateLimiter::hit($cooldownKey, self::RESEND_COOLDOWN_SECONDS);

        $user = User::whereRaw('LOWER(email) = ?', [$email])->first();

        if ($user && $user->is_active) {
            $code = (string) random_int(100000, 999999);

            DB::table('password_reset_tokens')->updateOrInsert(
                ['email' => $user->email],
                ['token' => Hash::make($code), 'created_at' => now()]
            );

            RateLimiter::clear($this->attemptsKey($user->email));

            try {
                Mail::html($this->emailHtml($user->name, $code), function ($message) use ($user) {
                    $message->to($user->email)->subject('رمز إعادة تعيين كلمة المرور - ساحة التنافس');
                });
            } catch (\Throwable $e) {
                Log::error('Password reset email failed to send.', ['error' => $e->getMessage()]);
            }
        }

        return response()->json(['message' => self::GENERIC_SENT_MESSAGE]);
    }

    public function reset(Request $request): JsonResponse
    {
        $validated = $request->validate([
            'email' => ['required', 'email', 'max:255'],
            'code' => ['required', 'digits:6'],
            'password' => ['required', 'string', 'min:8', 'confirmed'],
        ]);

        $email = Str::lower(trim($validated['email']));
        $user = User::whereRaw('LOWER(email) = ?', [$email])->first();
        $invalid = ValidationException::withMessages([
            'code' => ['الرمز غير صحيح أو منتهي الصلاحية.'],
        ]);

        if (! $user) {
            throw $invalid;
        }

        $attemptsKey = $this->attemptsKey($user->email);

        if (RateLimiter::tooManyAttempts($attemptsKey, self::MAX_WRONG_ATTEMPTS)) {
            throw ValidationException::withMessages([
                'code' => ['تجاوزت عدد المحاولات المسموح. اطلب رمزاً جديداً.'],
            ]);
        }

        $row = DB::table('password_reset_tokens')->where('email', $user->email)->first();

        $expired = ! $row
            || ! $row->created_at
            || Carbon::parse($row->created_at)->addMinutes(self::CODE_TTL_MINUTES)->isPast();

        if ($expired || ! Hash::check($validated['code'], $row->token)) {
            RateLimiter::hit($attemptsKey, self::CODE_TTL_MINUTES * 60);

            throw $invalid;
        }

        DB::transaction(function () use ($user, $validated) {
            $user->update(['password' => Hash::make($validated['password'])]);
            DB::table('password_reset_tokens')->where('email', $user->email)->delete();
            // Whoever had the old password is signed out everywhere.
            $user->tokens()->delete();
        });

        RateLimiter::clear($attemptsKey);

        return response()->json(['message' => 'تم تغيير كلمة المرور بنجاح. يمكنك تسجيل الدخول الآن.']);
    }

    private function attemptsKey(string $email): string
    {
        return 'password-reset-verify:'.Str::lower($email);
    }

    private function emailHtml(string $name, string $code): string
    {
        $name = e($name);
        $minutes = self::CODE_TTL_MINUTES;

        return <<<HTML
<div dir="rtl" style="font-family:Tahoma,Arial,sans-serif;max-width:480px;margin:auto;padding:24px;color:#202124">
  <h2 style="margin:0 0 12px">ساحة التنافس</h2>
  <p>مرحباً {$name}،</p>
  <p>طلبت إعادة تعيين كلمة المرور. استخدم هذا الرمز في التطبيق:</p>
  <p style="font-size:32px;font-weight:bold;letter-spacing:8px;text-align:center;background:#F3ECF0;border-radius:12px;padding:16px;direction:ltr">{$code}</p>
  <p>الرمز صالح لمدة {$minutes} دقيقة.</p>
  <p style="color:#6F7177;font-size:13px">إذا لم تطلب ذلك، تجاهل هذه الرسالة وستبقى كلمة مرورك كما هي.</p>
</div>
HTML;
    }
}
