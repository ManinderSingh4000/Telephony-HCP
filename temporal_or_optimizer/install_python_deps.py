#!/usr/bin/env python3
"""
Python dependencies installer for AI-first booking system
Installs all required ML and data science packages
"""

import subprocess
import sys
import os

def install_package(package):
    """Install a single package using pip"""
    try:
        print(f"Installing {package}...")
        subprocess.check_call([sys.executable, "-m", "pip", "install", package])
        print(f"✅ Successfully installed {package}")
        return True
    except subprocess.CalledProcessError as e:
        print(f"❌ Failed to install {package}: {e}")
        return False

def main():
    """Install all required Python packages"""
    
    # Core ML packages (from Dockerfile)
    core_packages = [
        "dspy>=2.0.0",
        "torch>=2.0.0", 
        "transformers>=4.30.0",
        "fastapi>=0.100.0",
        "uvicorn>=0.23.0",
        "ortools>=9.0.0"
    ]
    
    # Scientific computing
    scientific_packages = [
        "numpy>=1.24.0",
        "scipy>=1.10.0", 
        "scikit-learn>=1.3.0"
    ]
    
    # Additional packages for production
    additional_packages = [
        "pandas>=2.0.0",
        "matplotlib>=3.7.0",
        "seaborn>=0.12.0",
        "requests>=2.31.0",
        "httpx>=0.24.0",
        "python-dateutil>=2.8.0",
        "pytz>=2023.3",
        "python-dotenv>=1.0.0",
        "pydantic>=2.0.0",
        "structlog>=23.0.0"
    ]
    
    # Development packages
    dev_packages = [
        "pytest>=7.4.0",
        "pytest-asyncio>=0.21.0",
        "black>=23.0.0",
        "flake8>=6.0.0"
    ]
    
    all_packages = core_packages + scientific_packages + additional_packages + dev_packages
    
    print("🚀 Starting Python package installation for AI-first booking system...")
    print(f"Total packages to install: {len(all_packages)}")
    
    successful = 0
    failed = []
    
    for package in all_packages:
        if install_package(package):
            successful += 1
        else:
            failed.append(package)
    
    print(f"\n📊 Installation Summary:")
    print(f"✅ Successfully installed: {successful}/{len(all_packages)} packages")
    
    if failed:
        print(f"❌ Failed packages: {len(failed)}")
        for pkg in failed:
            print(f"  - {pkg}")
        return False
    else:
        print("🎉 All packages installed successfully!")
        return True

if __name__ == "__main__":
    success = main()
    sys.exit(0 if success else 1)
