import { useState } from 'react';
import { GoogleAuthProvider, signInWithPopup } from 'firebase/auth';
import { auth } from '../lib/firebase';
import { MascotMark } from './CuteIcons';

export function AuthView() {
  const [loading, setLoading] = useState(false);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  async function handleGoogleSignIn() {
    setLoading(true);
    setErrorMsg(null);
    try {
      const provider = new GoogleAuthProvider();
      await signInWithPopup(auth, provider);
    } catch (err) {
      const message = err instanceof Error ? err.message : '登录失败，请稍后重试。';
      setErrorMsg(message);
    } finally {
      setLoading(false);
    }
  }

  return (
    <div className="min-h-screen bg-[#F7F8FA] flex items-center justify-center p-6">
      <div className="w-full max-w-md bg-white border border-[#ECEEF2] rounded-3xl p-8 sm:p-10 shadow-sm space-y-8 text-center">
        <div className="flex flex-col items-center gap-3">
          <MascotMark className="w-20 h-20 ring-2 ring-[#FFE3DC]" />
          <div className="space-y-1">
            <h1 className="text-2xl font-bold tracking-tight text-[#2B2E34]">
              喵喵速记
            </h1>
            <p className="text-sm text-[#8E95A0]">
              清晰时间轴记账 · 多账本 · 双币种统计
            </p>
          </div>
        </div>

        <div className="grid grid-cols-3 gap-2 py-4 border-y border-[#F0F1F4] text-center">
          {[
            { title: '时间轴', desc: '按日归档' },
            { title: '趋势表', desc: '双币同图' },
            { title: '云同步', desc: '安全私密' },
          ].map((item) => (
            <div key={item.title} className="space-y-0.5">
              <p className="text-xs font-bold text-[#2B2E34]">{item.title}</p>
              <p className="text-[11px] text-[#8E95A0]">{item.desc}</p>
            </div>
          ))}
        </div>

        {errorMsg && (
          <div className="p-3 rounded-xl bg-[#FFF2F0] text-xs text-[#D94A38] text-left">
            {errorMsg}
          </div>
        )}

        <button
          type="button"
          onClick={handleGoogleSignIn}
          disabled={loading}
          className="w-full h-12 rounded-full coral-gradient text-white text-sm font-bold shadow-sm hover:opacity-95 active:scale-[0.98] transition-all disabled:opacity-50 cursor-pointer"
        >
          {loading ? '正在验证身份...' : '使用 Google 账号登录'}
        </button>

        <p className="text-xs text-[#8E95A0]">
          账目数据仅对你本人可见，支持人民币与美元独立统计。
        </p>
      </div>
    </div>
  );
}
