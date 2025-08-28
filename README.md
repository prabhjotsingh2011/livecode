# LiveCode Deployment Script

**Universal deployment script** for Node.js (or other) projects with PM2.

## Features

- Store multiple project configurations
- Automatic git pull, build, PM2 reload/restart
- Fail-safe rollback if build fails
- CLI commands: add, update, remove, list, deploy
- Fully configurable GitHub credentials per project

## Installation

```bash
# Clone the repo
git clone https://github.com/prabhjotsingh2011/livecode.git
cd livecode

# Make script executable
chmod +x livecode.sh

# Move to global path for easy usage
sudo mv livecode.sh /usr/local/bin/livecode
```

## Installation 2 (easy)

```bash
curl -o livecode https://raw.githubusercontent.com/prabhjotsingh2011/livecode/main/livecode
chmod +x livecode
sudo mv livecode /usr/local/bin/

