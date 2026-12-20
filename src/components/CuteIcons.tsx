import {
  Award,
  Banknote,
  Briefcase,
  Cat,
  CreditCard,
  Dumbbell,
  Gamepad2,
  Gift,
  GraduationCap,
  HeartPulse,
  Home,
  Landmark,
  Plane,
  Receipt,
  Repeat,
  Send,
  Shirt,
  ShoppingBag,
  Smartphone,
  Sparkles,
  Star,
  Tag,
  TrendingUp,
  Utensils,
  Wallet,
} from 'lucide-react';
import type { AccountType, CategoryType } from '../types/ledger';

export const APP_ICON_URL = '/assets/aistudio/048c2556879ddf647655d476a6f79ed0_4b05a5b7.jpg';

export function MascotMark({ className = 'w-8 h-8' }: { className?: string }) {
  return (
    <img
      src={APP_ICON_URL}
      alt="喵喵速记"
      className={`${className} rounded-full object-cover object-center shrink-0 ring-1 ring-black/5 shadow-[0_2px_8px_rgba(242,108,87,0.16)]`}
      draggable={false}
    />
  );
}

const OUTLINE_COLORS = [
  '#E09B24', // Warm amber (matches 餐饮/工资)
  '#3D99B5', // Cerulean (matches 日用品)
  '#2E9E77', // Mint green (matches 交通/住宿)
  '#C95A6B', // Dusty rose (matches 医疗/人情)
  '#5A73C4', // Soft indigo (matches 娱乐)
  '#8B6CE8', // Soft lavender
  '#B0745A', // Terracotta (matches 服饰/旅游)
  '#6E8A6E', // Sage
];

function hashName(name: string): number {
  let h = 0;
  for (let i = 0; i < name.length; i += 1) {
    h = (h * 31 + name.charCodeAt(i)) >>> 0;
  }
  return h;
}

export function getCategoryLineColor(name: string, type: CategoryType): string {
  if (/餐|饭|吃|食|外卖|零食|奶茶|水果|工资|薪/.test(name)) return '#E09B24';
  if (/日用|购|淘宝|买|网费|话费/.test(name)) return '#3D99B5';
  if (/交通|车|地铁|公交|油|出行|换汇|住宿|家|房|物业/.test(name)) return '#2E9E77';
  if (/医|药|健康|体检|红包|礼|人情/.test(name)) return '#C95A6B';
  if (/娱乐|玩|游戏|电影|书影/.test(name)) return '#5A73C4';
  if (/旅|机票|酒店|飞|服饰|衣|鞋/.test(name)) return '#B0745A';
  if (/投资|理财|股|基金|收益|利息|奖金/.test(name)) return '#2BB69B';
  if (type === 'income') return '#2BB69B';
  return OUTLINE_COLORS[hashName(name) % OUTLINE_COLORS.length];
}

export function getCategoryPastel(name: string, type: CategoryType) {
  const fg = getCategoryLineColor(name, type);
  return { bg: `${fg}18`, fg };
}

export function CategoryIconBadge({
  name,
  type,
  size = 'md',
  active = false,
}: {
  name: string;
  type: CategoryType;
  size?: 'sm' | 'md' | 'lg';
  active?: boolean;
}) {
  const color = getCategoryLineColor(name, type);
  const iconClass = size === 'sm' ? 'w-4 h-4' : size === 'lg' ? 'w-6 h-6' : 'w-[18px] h-[18px]';
  const boxClass =
    size === 'sm'
      ? 'w-9 h-9 rounded-full flex items-center justify-center shrink-0'
      : size === 'lg'
        ? 'w-12 h-12 rounded-full flex items-center justify-center shrink-0'
        : 'w-10 h-10 rounded-full flex items-center justify-center shrink-0';

  const renderIcon = () => {
    const props = { className: iconClass, strokeWidth: 1.6 };
    if (/餐|饭|吃|食|外卖|零食|奶茶|水果|咖啡|饮|茶/.test(name)) return <Utensils {...props} />;
    if (/健身|运动|瑜伽/.test(name)) return <Dumbbell {...props} />;
    if (/猫|宠|狗/.test(name)) return <Cat {...props} />;
    if (/换汇|转账/.test(name)) return <Repeat {...props} />;
    if (/交通|车|地铁|公交|油|出行/.test(name)) return <Send {...props} />;
    if (/旅|机票|酒店|飞/.test(name)) return <Plane {...props} />;
    if (/家|房|物业|水电|租|住宿|公积/.test(name)) return <Home {...props} />;
    if (/话费|网费|手机|通讯/.test(name)) return <Smartphone {...props} />;
    if (/购|买|日用|书影|淘宝|数码/.test(name)) return <ShoppingBag {...props} />;
    if (/服|衣|鞋|包|饰/.test(name)) return <Shirt {...props} />;
    if (/学|课|书|教育/.test(name)) return <GraduationCap {...props} />;
    if (/医|药|健康|体检/.test(name)) return <HeartPulse {...props} />;
    if (/玩|游戏|娱乐|电影|聚/.test(name)) return <Gamepad2 {...props} />;
    if (/礼|红包|人情/.test(name)) return <Gift {...props} />;
    if (/薪|工资|月薪/.test(name)) return <Wallet {...props} />;
    if (/奖|绩效|分红/.test(name)) return <Award {...props} />;
    if (/副业|兼职|项目/.test(name)) return <Briefcase {...props} />;
    if (/理财|股|基金|收益|利息|投资/.test(name)) return <TrendingUp {...props} />;
    if (/其他/.test(name)) return <Star {...props} />;
    if (type === 'income') return <Sparkles {...props} />;
    if (name.includes('支出')) return <Receipt {...props} />;
    return <Tag {...props} />;
  };

  return (
    <span
      className={boxClass}
      style={{
        backgroundColor: active ? `${color}1A` : '#FFFFFF',
        color,
        border: `1.5px solid ${active ? color : `${color}99`}`,
      }}
    >
      {renderIcon()}
    </span>
  );
}

export function AccountIconBadge({
  type,
  color = '#F26C57',
  size = 'md',
}: {
  type: AccountType;
  color?: string;
  size?: 'sm' | 'md';
}) {
  const iconClass = size === 'sm' ? 'w-4 h-4' : 'w-5 h-5';
  const boxClass =
    size === 'sm'
      ? 'w-8 h-8 rounded-full flex items-center justify-center shrink-0'
      : 'w-10 h-10 rounded-full flex items-center justify-center shrink-0';

  const props = { className: iconClass, strokeWidth: 1.7 };
  const icon =
    type === 'cash' ? (
      <Banknote {...props} />
    ) : type === 'bank' ? (
      <Landmark {...props} />
    ) : type === 'credit' ? (
      <CreditCard {...props} />
    ) : type === 'investment' ? (
      <TrendingUp {...props} />
    ) : (
      <Wallet {...props} />
    );

  return (
    <span
      className={boxClass}
      style={{
        backgroundColor: `${color}14`,
        color,
        border: `1.5px solid ${color}80`,
      }}
    >
      {icon}
    </span>
  );
}
