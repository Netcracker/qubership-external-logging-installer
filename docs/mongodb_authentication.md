# Enable Authentication to MongoDB

* [Enable Authentication to MongoDB](#enable-authentication-to-mongodb)
  * [Supply credentials](#supply-credentials)
  * [User details](#user-details)

Graylog uses MongoDB to store configurations. In earlier versions of `external-logging-installer`, MongoDB was
installed without any access control enabled so that Graylog could connect to MongoDB without supplying credentials.
However, this is considered as security vulnerability. In order to fix this, authentication has been enabled.
Note that the access control is enabled by default and it's not possible to disable it.

## Supply credentials

`mongodb_root_username` and `mongodb_root_password` variables are used to supply admin user credentials.
Product uses default credentials (admin/admin).

`mongodb_graylog_username` and `mongodb_graylog_password` variables are used to supply graylog user credentials.
Product uses default credentials (graylog/graylog).

These parameters can be changed during deployment.

## User details

MongoDB runs with access control, which needs an admin user in the `admin` database, the
`authenticationDatabase`. On an empty data directory, the MongoDB image creates that user from the
`MONGO_INITDB_ROOT_USERNAME` and `MONGO_INITDB_ROOT_PASSWORD` environment variables, which the playbook sets from
`mongodb_root_username` and `mongodb_root_password`. On an existing data directory, MongoDB ignores these variables
and keeps its users. The playbook no longer starts MongoDB without access control, so when the database has no admin
user, the run stops: create the user in the `admin` database first.

The playbook then logs in as the admin user and creates the `graylog` user in the `graylog` database with the
`readWrite` role, unless it exists. Graylog connects to MongoDB as this user. The playbook does not change the
password of an existing user.
