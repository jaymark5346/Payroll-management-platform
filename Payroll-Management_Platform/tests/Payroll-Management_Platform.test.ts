import { describe, it, expect, beforeEach } from 'vitest';

// Mock Clarity contract interaction functions
// In a real setup, you'd use @stacks/transactions and @stacks/testing
const mockContract = {
  state: {
    employees: new Map(),
    payrollHistory: new Map(),
    admins: new Map(),
    contractBalance: 0,
    nextEmployeeId: 1,
    currentTimestamp: 1,
    taxRates: {
      federal: 2200, // 22%
      state: 500,    // 5%
      socialSecurity: 620, // 6.2%
      medicare: 145  // 1.45%
    }
  },

  // Mock contract functions
  addEmployee(walletAddress, name, position, salary, caller) {
    if (!this.state.admins.has(caller) && caller !== 'contract-owner') {
      return { error: 'err-unauthorized' };
    }
    if (this.state.employees.has(walletAddress)) {
      return { error: 'err-already-exists' };
    }
    if (salary <= 0) {
      return { error: 'err-invalid-amount' };
    }

    const employeeId = this.state.nextEmployeeId;
    this.state.employees.set(walletAddress, {
      employeeId,
      walletAddress,
      name,
      position,
      salary,
      isActive: true,
      hireDate: this.state.currentTimestamp
    });
    
    this.state.nextEmployeeId++;
    this.state.currentTimestamp++;
    return { success: true, employeeId };
  },

  calculateNetPay(grossPay) {
    const federalTax = Math.floor((grossPay * this.state.taxRates.federal) / 10000);
    const stateTax = Math.floor((grossPay * this.state.taxRates.state) / 10000);
    const socialSecurity = Math.floor((grossPay * this.state.taxRates.socialSecurity) / 10000);
    const medicare = Math.floor((grossPay * this.state.taxRates.medicare) / 10000);
    const totalDeductions = federalTax + stateTax + socialSecurity + medicare;
    
    return {
      grossPay,
      federalTax,
      stateTax,
      socialSecurity,
      medicare,
      totalDeductions,
      netPay: grossPay - totalDeductions
    };
  },

  processPayroll(employeeId, payPeriod, caller) {
    if (!this.state.admins.has(caller) && caller !== 'contract-owner') {
      return { error: 'err-unauthorized' };
    }

    const employee = Array.from(this.state.employees.values())
      .find(emp => emp.employeeId === employeeId);
    
    if (!employee) {
      return { error: 'err-not-found' };
    }
    if (!employee.isActive) {
      return { error: 'err-unauthorized' };
    }

    const payCalculation = this.calculateNetPay(employee.salary);
    
    if (this.state.contractBalance < payCalculation.netPay) {
      return { error: 'err-insufficient-funds' };
    }

    const payrollKey = `${employeeId}-${payPeriod}`;
    if (this.state.payrollHistory.has(payrollKey)) {
      return { error: 'err-already-exists' };
    }

    // Process payment
    this.state.payrollHistory.set(payrollKey, {
      employeeId,
      payPeriod,
      ...payCalculation,
      paymentDate: this.state.currentTimestamp,
      isPaid: true
    });

    this.state.contractBalance -= payCalculation.netPay;
    this.state.currentTimestamp++;

    return {
      success: true,
      employeeId,
      payPeriod,
      grossPay: employee.salary,
      netPay: payCalculation.netPay,
      paymentDate: this.state.currentTimestamp - 1
    };
  },

  fundContract(amount) {
    if (amount <= 0) {
      return { error: 'err-invalid-amount' };
    }
    this.state.contractBalance += amount;
    return { success: true };
  },

  addAdmin(adminAddress, caller) {
    if (caller !== 'contract-owner') {
      return { error: 'err-owner-only' };
    }
    this.state.admins.set(adminAddress, { isAdmin: true });
    return { success: true };
  },

  reset() {
    this.state.employees.clear();
    this.state.payrollHistory.clear();
    this.state.admins.clear();
    this.state.contractBalance = 0;
    this.state.nextEmployeeId = 1;
    this.state.currentTimestamp = 1;
  }
};

describe('Payroll Management Contract', () => {
  beforeEach(() => {
    mockContract.reset();
    // Add contract owner as admin
    mockContract.state.admins.set('contract-owner', { isAdmin: true });
  });

  describe('Employee Management', () => {
    it('should add a new employee successfully', () => {
      const result = mockContract.addEmployee(
        'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM',
        'John Doe',
        'Developer',
        100000,
        'contract-owner'
      );

      expect(result.success).toBe(true);
      expect(result.employeeId).toBe(1);
      expect(mockContract.state.employees.size).toBe(1);
    });

    it('should reject adding employee with invalid salary', () => {
      const result = mockContract.addEmployee(
        'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM',
        'John Doe',
        'Developer',
        0,
        'contract-owner'
      );

      expect(result.error).toBe('err-invalid-amount');
    });

    it('should reject duplicate employee wallet address', () => {
      const walletAddress = 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM';
      
      mockContract.addEmployee(walletAddress, 'John Doe', 'Developer', 100000, 'contract-owner');
      const result = mockContract.addEmployee(walletAddress, 'Jane Doe', 'Designer', 90000, 'contract-owner');

      expect(result.error).toBe('err-already-exists');
    });

    it('should reject non-admin trying to add employee', () => {
      const result = mockContract.addEmployee(
        'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM',
        'John Doe',
        'Developer',
        100000,
        'random-user'
      );

      expect(result.error).toBe('err-unauthorized');
    });
  });

  describe('Tax Calculations', () => {
    it('should calculate taxes correctly', () => {
      const grossPay = 100000;
      const result = mockContract.calculateNetPay(grossPay);

      expect(result.grossPay).toBe(100000);
      expect(result.federalTax).toBe(22000); // 22%
      expect(result.stateTax).toBe(5000);    // 5%
      expect(result.socialSecurity).toBe(6200); // 6.2%
      expect(result.medicare).toBe(1450);    // 1.45%
      expect(result.totalDeductions).toBe(34650);
      expect(result.netPay).toBe(65350);
    });

    it('should handle small salary calculations', () => {
      const grossPay = 1000;
      const result = mockContract.calculateNetPay(grossPay);

      expect(result.netPay).toBe(653); // After all deductions
    });
  });

  describe('Payroll Processing', () => {
    beforeEach(() => {
      // Add employee and fund contract
      mockContract.addEmployee(
        'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM',
        'John Doe',
        'Developer',
        100000,
        'contract-owner'
      );
      mockContract.fundContract(70000);
    });

    it('should process payroll successfully', () => {
      const result = mockContract.processPayroll(1, 202401, 'contract-owner');

      expect(result.success).toBe(true);
      expect(result.employeeId).toBe(1);
      expect(result.payPeriod).toBe(202401);
      expect(result.netPay).toBe(65350);
      expect(mockContract.state.contractBalance).toBe(4650); // 70000 - 65350
    });

    it('should reject payroll processing with insufficient funds', () => {
      mockContract.state.contractBalance = 1000; // Insufficient
      const result = mockContract.processPayroll(1, 202401, 'contract-owner');

      expect(result.error).toBe('err-insufficient-funds');
    });

    it('should reject duplicate payroll for same period', () => {
      mockContract.processPayroll(1, 202401, 'contract-owner');
      const result = mockContract.processPayroll(1, 202401, 'contract-owner');

      expect(result.error).toBe('err-already-exists');
    });

    it('should reject non-admin processing payroll', () => {
      const result = mockContract.processPayroll(1, 202401, 'random-user');

      expect(result.error).toBe('err-unauthorized');
    });
  });

  describe('Contract Funding', () => {
    it('should fund contract successfully', () => {
      const result = mockContract.fundContract(50000);

      expect(result.success).toBe(true);
      expect(mockContract.state.contractBalance).toBe(50000);
    });

    it('should reject invalid funding amount', () => {
      const result = mockContract.fundContract(0);

      expect(result.error).toBe('err-invalid-amount');
    });
  });

  describe('Admin Management', () => {
    it('should add admin successfully', () => {
      const result = mockContract.addAdmin('new-admin', 'contract-owner');

      expect(result.success).toBe(true);
      expect(mockContract.state.admins.has('new-admin')).toBe(true);
    });

    it('should reject non-owner adding admin', () => {
      const result = mockContract.addAdmin('new-admin', 'random-user');

      expect(result.error).toBe('err-owner-only');
    });
  });

  describe('Integration Tests', () => {
    it('should handle complete payroll workflow', () => {
      // Add admin
      mockContract.addAdmin('hr-admin', 'contract-owner');
      
      // Add multiple employees
      mockContract.addEmployee('ST1EMPLOYEE1', 'Alice Smith', 'Manager', 120000, 'hr-admin');
      mockContract.addEmployee('ST1EMPLOYEE2', 'Bob Johnson', 'Developer', 90000, 'hr-admin');
      
      // Fund contract
      mockContract.fundContract(200000);
      
      // Process payroll for both employees
      const result1 = mockContract.processPayroll(1, 202401, 'hr-admin');
      const result2 = mockContract.processPayroll(2, 202401, 'hr-admin');
      
      expect(result1.success).toBe(true);
      expect(result2.success).toBe(true);
      expect(mockContract.state.payrollHistory.size).toBe(2);
      
      // Check remaining balance
      const expectedDeduction1 = 120000 - mockContract.calculateNetPay(120000).netPay;
      const expectedDeduction2 = 90000 - mockContract.calculateNetPay(90000).netPay;
      const expectedBalance = 200000 - mockContract.calculateNetPay(120000).netPay - mockContract.calculateNetPay(90000).netPay;
      
      expect(mockContract.state.contractBalance).toBe(expectedBalance);
    });
  });
});