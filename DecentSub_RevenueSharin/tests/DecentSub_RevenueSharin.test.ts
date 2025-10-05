import { describe, it, expect, beforeEach } from 'vitest';
import { Cl } from '@stacks/transactions';

const accounts = simnet.getAccounts();
const deployer = accounts.get('deployer')!;
const provider1 = accounts.get('wallet_1')!;
const subscriber1 = accounts.get('wallet_2')!;
const stakeholder1 = accounts.get('wallet_3')!;

describe('Decentralized Subscription Revenue Sharing', () => {
  beforeEach(() => {
    simnet.setEpoch('3.0');
  });

  it('should register a provider successfully', () => {
    const { result } = simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'register-provider',
      [Cl.stringAscii('Test Provider')],
      provider1
    );
    
    expect(result).toBeOk(Cl.bool(true));
  });

  it('should create a subscription plan', () => {
    // First register provider
    simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'register-provider',
      [Cl.stringAscii('Test Provider')],
      provider1
    );

    // Create plan
    const { result } = simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'create-subscription-plan',
      [Cl.stringAscii('Basic Plan'), Cl.uint(1000000)],
      provider1
    );
    
    expect(result).toBeOk(Cl.bool(true));
  });

  it('should add a stakeholder with revenue share', () => {
    // Register provider
    simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'register-provider',
      [Cl.stringAscii('Test Provider')],
      provider1
    );

    // Add stakeholder with 20% share
    const { result } = simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'add-stakeholder',
      [Cl.principal(stakeholder1), Cl.uint(20)],
      provider1
    );
    
    expect(result).toBeOk(Cl.bool(true));
  });

  it('should subscribe to a plan and distribute revenue', () => {
    const currentTime = 1700000000;
    const subscriptionPrice = 1000000;

    // Register provider
    simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'register-provider',
      [Cl.stringAscii('Test Provider')],
      provider1
    );

    // Create plan
    simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'create-subscription-plan',
      [Cl.stringAscii('Premium Plan'), Cl.uint(subscriptionPrice)],
      provider1
    );

    // Subscribe
    const { result } = simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'subscribe',
      [Cl.principal(provider1), Cl.uint(1), Cl.uint(currentTime)],
      subscriber1
    );
    
    expect(result).toBeOk(Cl.bool(true));

    // Check pending withdrawal for provider (90% after 10% platform fee)
    const { result: withdrawal } = simnet.callReadOnlyFn(
      'DecentSub_RevenueSharin',
      'get-pending-withdrawal',
      [Cl.principal(provider1)],
      provider1
    );
    
    expect(withdrawal).toBeOk(Cl.uint(900000)); // 1000000 - 10% = 900000
  });

  it('should check if subscription is active', () => {
    const currentTime = 1700000000;
    const futureTime = 1700000001;

    // Setup
    simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'register-provider',
      [Cl.stringAscii('Test Provider')],
      provider1
    );

    simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'create-subscription-plan',
      [Cl.stringAscii('Basic Plan'), Cl.uint(1000000)],
      provider1
    );

    simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'subscribe',
      [Cl.principal(provider1), Cl.uint(1), Cl.uint(currentTime)],
      subscriber1
    );

    // Check if active
    const { result } = simnet.callReadOnlyFn(
      'DecentSub_RevenueSharin',
      'is-subscription-active',
      [Cl.principal(subscriber1), Cl.principal(provider1), Cl.uint(futureTime)],
      subscriber1
    );
    
    expect(result).toBe(Cl.bool(true));
  });

  it('should distribute revenue to stakeholder', () => {
    const currentTime = 1700000000;

    // Setup provider and stakeholder
    simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'register-provider',
      [Cl.stringAscii('Test Provider')],
      provider1
    );

    simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'add-stakeholder',
      [Cl.principal(stakeholder1), Cl.uint(30)],
      provider1
    );

    simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'create-subscription-plan',
      [Cl.stringAscii('Plan'), Cl.uint(1000000)],
      provider1
    );

    // Subscribe to generate revenue
    simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'subscribe',
      [Cl.principal(provider1), Cl.uint(1), Cl.uint(currentTime)],
      subscriber1
    );

    // Distribute 300000 to stakeholder
    const { result } = simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'distribute-to-stakeholder',
      [Cl.principal(stakeholder1), Cl.uint(300000)],
      provider1
    );
    
    expect(result).toBeOk(Cl.bool(true));

    // Check stakeholder balance
    const { result: stakeholderBalance } = simnet.callReadOnlyFn(
      'DecentSub_RevenueSharin',
      'get-pending-withdrawal',
      [Cl.principal(stakeholder1)],
      stakeholder1
    );
    
    expect(stakeholderBalance).toBeOk(Cl.uint(300000));
  });

  it('should allow withdrawal of earnings', () => {
    const currentTime = 1700000000;

    // Setup and generate revenue
    simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'register-provider',
      [Cl.stringAscii('Test Provider')],
      provider1
    );

    simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'create-subscription-plan',
      [Cl.stringAscii('Plan'), Cl.uint(1000000)],
      provider1
    );

    simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'subscribe',
      [Cl.principal(provider1), Cl.uint(1), Cl.uint(currentTime)],
      subscriber1
    );

    // Withdraw
    const { result } = simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'withdraw',
      [],
      provider1
    );
    
    expect(result).toBeOk(Cl.uint(900000));

    // Balance should be zero after withdrawal
    const { result: balance } = simnet.callReadOnlyFn(
      'DecentSub_RevenueSharin',
      'get-pending-withdrawal',
      [Cl.principal(provider1)],
      provider1
    );
    
    expect(balance).toBeOk(Cl.uint(0));
  });

  it('should cancel subscription', () => {
    const currentTime = 1700000000;

    // Setup
    simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'register-provider',
      [Cl.stringAscii('Test Provider')],
      provider1
    );

    simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'create-subscription-plan',
      [Cl.stringAscii('Plan'), Cl.uint(1000000)],
      provider1
    );

    simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'subscribe',
      [Cl.principal(provider1), Cl.uint(1), Cl.uint(currentTime)],
      subscriber1
    );

    // Cancel subscription
    const { result } = simnet.callPublicFn(
      'DecentSub_RevenueSharin',
      'cancel-subscription',
      [Cl.principal(provider1)],
      subscriber1
    );
    
    expect(result).toBeOk(Cl.bool(true));
  });
});